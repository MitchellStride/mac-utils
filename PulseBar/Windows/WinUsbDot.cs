// Loaded by Add-Type on Windows PowerShell 5.1 and PowerShell 7.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace PulseBar
{
    public sealed class WinUsbDot : IDisposable
    {
        private const string DotId = @"USB\VID_1A86&PID_FE10\";
        private const uint PresentUsb = 0x00000101; // CM_GETIDLIST_FILTER_PRESENT | FILTER_ENUMERATOR
        private const uint ActiveInterfaces = 0;    // CM_GET_DEVICE_INTERFACE_LIST_PRESENT
        private const uint BufferSmall = 0x1a;     // CR_BUFFER_SMALL
        private const uint NoInterface = 0x37;     // CR_NO_SUCH_DEVICE_INTERFACE
        private static readonly Guid UsbDevice = new Guid("a5dcbf10-6530-11d2-901f-00c04fb951ed");
        private readonly SafeFileHandle file;
        private readonly UsbHandle usb;

        private WinUsbDot(SafeFileHandle file, UsbHandle usb)
        {
            this.file = file;
            this.usb = usb;
        }

        // Count live physical devices before opening any paths. One device may
        // expose several interface GUIDs, or none if its driver is missing.
        public static WinUsbDot Open()
        {
            string instance = null;
            foreach (string id in PresentList(null, Guid.Empty))
            {
                if (!id.StartsWith(DotId, StringComparison.OrdinalIgnoreCase)) continue;
                if (instance != null)
                    throw new IOException("More than one SidePulse Dot is connected. Connect just one Dot.");
                instance = id;
            }
            if (instance == null) return null;

            int error = 0;
            foreach (Guid guid in InterfaceGuids(instance))
            {
                foreach (string path in PresentList(instance, guid))
                {
                    // GENERIC_READ | GENERIC_WRITE, share read/write, OPEN_EXISTING,
                    // FILE_FLAG_OVERLAPPED (required even for synchronous WinUSB calls).
                    SafeFileHandle device = CreateFileW(path, 0xc0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
                    if (!device.IsInvalid)
                    {
                        UsbHandle handle;
                        if (WinUsb_Initialize(device, out handle)) return new WinUsbDot(device, handle);
                    }
                    int code = Marshal.GetLastWin32Error();
                    device.Dispose();
                    if (error == 0) error = code;
                }
            }
            string detail = error == 0 ? "No active WinUSB interface." : new Win32Exception(error).Message.TrimEnd('.') + ".";
            throw new IOException("Windows sees the Dot but cannot open it. " + detail +
                " Close other LED controllers and check the Dot's WinUSB binding in Device Manager.");
        }

        // Both Configuration Manager calls return UTF-16 MULTI_SZ buffers.
        // A hotplug between sizing and filling can change the required length.
        private static string[] PresentList(string instance, Guid guid)
        {
            for (int attempt = 0; attempt < 3; attempt++)
            {
                uint size;
                uint result = instance == null
                    ? CM_Get_Device_ID_List_SizeW(out size, "USB", PresentUsb)
                    : CM_Get_Device_Interface_List_SizeW(out size, ref guid, instance, ActiveInterfaces);
                if (instance != null && result == NoInterface) return new string[0];
                if (result != 0) throw DiscoveryError(result);
                if (size < 2) return new string[0];
                char[] buffer = new char[size];
                result = instance == null
                    ? CM_Get_Device_ID_ListW("USB", buffer, size, PresentUsb)
                    : CM_Get_Device_Interface_ListW(ref guid, instance, buffer, size, ActiveInterfaces);
                if (result == BufferSmall) continue;
                if (instance != null && result == NoInterface) return new string[0];
                if (result != 0) throw DiscoveryError(result);
                return new string(buffer).Split(new char[] { '\0' }, StringSplitOptions.RemoveEmptyEntries);
            }
            throw DiscoveryError(BufferSmall);
        }

        private static IOException DiscoveryError(uint result)
        {
            return new IOException("USB discovery failed (ConfigMgr 0x" + result.ToString("X") +
                "). Reconnect the Dot and try again.");
        }

        private static List<Guid> InterfaceGuids(string instance)
        {
            List<Guid> guids = new List<Guid>();
            // Only read the instance selected by the live PnP query above.
            string path = @"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Enum\" + instance;
            try
            {
                string service = Registry.GetValue(path, "Service", null) as string;
                if (String.Equals(service, "USBSTOR", StringComparison.OrdinalIgnoreCase))
                    throw new IOException("The Dot is in drive mode. Enable Work Mode on the Mac first or use its mounted drive.");
                if (!String.IsNullOrEmpty(service) && !String.Equals(service, "WinUSB", StringComparison.OrdinalIgnoreCase))
                    throw new IOException("The Dot is using " + service + ". Direct control requires WinUSB. Check Device Manager.");
                string parameters = path + @"\Device Parameters";
                AddGuids(guids, Registry.GetValue(parameters, "DeviceInterfaceGUIDs", null));
                AddGuids(guids, Registry.GetValue(parameters, "DeviceInterfaceGUID", null));
            }
            catch (UnauthorizedAccessException) { } // Try the standard USB device interface below.
            catch (System.Security.SecurityException) { }
            guids.Add(UsbDevice);
            return guids;
        }

        private static void AddGuids(List<Guid> guids, object value)
        {
            string[] values = value as string[] ?? new string[] { value as string };
            foreach (string text in values)
            {
                Guid guid;
                if (Guid.TryParse(text, out guid) && guid != Guid.Empty && guid != UsbDevice && !guids.Contains(guid))
                    guids.Add(guid);
            }
        }

        public byte[] Read(byte request, ushort length)
        {
            if (!((request == 0x54 && length == 48) || (request == 0x53 && length == 8) ||
                  (request == 0x51 && length == 16)))
                throw new ArgumentException("Expected a Dot identity, storage status or LED status request.");
            byte[] data = new byte[length];
            Transfer(0xc0, request, 0, data);
            return data;
        }

        public void Write(ushort tag, byte[] data)
        {
            if (tag == 0) throw new ArgumentOutOfRangeException("tag");
            if (data == null || data.Length < 1 || data.Length > 512)
                throw new ArgumentException("A Dot LED program must be 1 to 512 bytes.");
            // One live LED transfer only. The caller checks the tag even on error.
            Transfer(0x40, 0x50, tag, data);
        }

        private void Transfer(byte type, byte request, ushort value, byte[] data)
        {
            SetupPacket setup = new SetupPacket {
                Type = type, Request = request, Value = value, Index = 0x5350, Length = (ushort)data.Length
            };
            uint actual;
            if (!WinUsb_ControlTransfer(usb, setup, data, (uint)data.Length, out actual, IntPtr.Zero))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            GC.KeepAlive(file);
            if (actual != data.Length) throw new IOException("Incomplete SidePulse USB transfer.");
        }

        public void Dispose()
        {
            usb.Dispose();
            file.Dispose();
        }

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct SetupPacket
        {
            public byte Type, Request;
            public ushort Value, Index, Length;
        }

        private sealed class UsbHandle : SafeHandleZeroOrMinusOneIsInvalid
        {
            public UsbHandle() : base(true) { }
            protected override bool ReleaseHandle() { return WinUsb_Free(handle); }
        }

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern uint CM_Get_Device_ID_List_SizeW(out uint size, string filter, uint flags);
        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern uint CM_Get_Device_ID_ListW(string filter, [Out] char[] buffer, uint size, uint flags);
        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern uint CM_Get_Device_Interface_List_SizeW(out uint size, ref Guid guid, string id, uint flags);
        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern uint CM_Get_Device_Interface_ListW(ref Guid guid, string id, [Out] char[] buffer, uint size, uint flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
        private static extern SafeFileHandle CreateFileW(string name, uint access, uint share,
            IntPtr security, uint disposition, uint flags, IntPtr template);
        [DllImport("winusb.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool WinUsb_Initialize(SafeFileHandle device, out UsbHandle handle);
        [DllImport("winusb.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool WinUsb_ControlTransfer(UsbHandle handle, SetupPacket setup,
            [In, Out] byte[] data, uint size, out uint transferred, IntPtr overlapped);
        [DllImport("winusb.dll", ExactSpelling = true)]
        private static extern bool WinUsb_Free(IntPtr handle);
    }
}
