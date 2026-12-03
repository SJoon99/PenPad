using System.ComponentModel;
using System.Drawing;
using System.Runtime.InteropServices;

namespace PenPad;

internal sealed class NativePenInput : IPenInput
{
    private const uint PenType = 3;
    private const uint NoVisualFeedback = 3;
    private const uint PressureMask = 1;
    private const int ErrorNotReady = 21;

    private readonly Rectangle bounds;
    private readonly Point origin;
    private nint device;
    private Point position;
    private bool inRange;
    private bool inContact;

    public NativePenInput(Rectangle bounds, Point virtualOrigin)
    {
        this.bounds = bounds;
        origin = virtualOrigin;
        device = CreateSyntheticPointerDevice(PenType, 1, NoVisualFeedback);
        if (device == 0)
            throw new Win32Exception(Marshal.GetLastPInvokeError());
    }

    public void Apply(PenEventKind kind, ushort x, ushort y, ushort pressure)
    {
        Point next = Map(bounds, origin, x, y);
        switch (kind)
        {
            case PenEventKind.Hover:
                Release();
                Send(next, PointerFlags.Update | PointerFlags.InRange);
                inRange = true;
                break;
            case PenEventKind.Down when !inContact:
                if (!inRange)
                {
                    Send(next, PointerFlags.Update | PointerFlags.InRange);
                    inRange = true;
                }
                Send(next, PointerFlags.Down | PointerFlags.InRange | PointerFlags.InContact, pressure);
                inContact = true;
                break;
            case PenEventKind.Drag when inContact:
                Send(next, PointerFlags.Update | PointerFlags.InRange | PointerFlags.InContact, pressure);
                break;
            case PenEventKind.Up when inContact:
                Release();
                break;
            case PenEventKind.Leave:
                Leave();
                break;
        }
    }

    internal static Point Map(Rectangle screen, Point virtualOrigin, ushort x, ushort y)
    {
        int px = (int)Math.Round(x * (screen.Width - 1d) / ushort.MaxValue);
        int py = (int)Math.Round(y * (screen.Height - 1d) / ushort.MaxValue);
        return new Point(screen.Left - virtualOrigin.X + px, screen.Top - virtualOrigin.Y + py);
    }

    private void Release()
    {
        if (!inContact)
            return;
        Send(position, PointerFlags.Up | PointerFlags.InRange);
        inContact = false;
    }

    private void Leave()
    {
        Release();
        if (!inRange)
            return;
        Send(position, PointerFlags.Update);
        inRange = false;
    }

    private void Send(Point point, PointerFlags flags, uint pressure = 0)
    {
        var data = new PointerTypeInfo
        {
            Type = PenType,
            Pointer = new PointerUnion
            {
                Pen = new PointerPenInfo
                {
                    Pointer = new PointerInfo
                    {
                        Type = PenType,
                        Id = 1,
                        Flags = flags,
                        Pixel = new PointI(point.X, point.Y),
                    },
                    Mask = PressureMask,
                    Pressure = pressure,
                },
            },
        };
        if (!InjectSyntheticPointerInput(device, in data, 1))
        {
            int error = Marshal.GetLastPInvokeError();
            if (error != ErrorNotReady)
                throw new Win32Exception(error);

            Thread.Sleep(1);
            if (!InjectSyntheticPointerInput(device, in data, 1))
                throw new Win32Exception(Marshal.GetLastPInvokeError());
        }
        position = point;
    }

    public void Dispose()
    {
        if (device == 0)
            return;
        try
        {
            Leave();
        }
        catch (Win32Exception)
        {
            // Destroy also tears down the pointer if the desktop stopped accepting input.
        }
        finally
        {
            DestroySyntheticPointerDevice(device);
            device = 0;
        }
    }

    [Flags]
    private enum PointerFlags : uint
    {
        InRange = 0x00000002,
        InContact = 0x00000004,
        Down = 0x00010000,
        Update = 0x00020000,
        Up = 0x00040000,
    }

    [StructLayout(LayoutKind.Sequential)]
    private readonly struct PointI(int x, int y)
    {
        public readonly int X = x;
        public readonly int Y = y;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RectangleI
    {
        public int Left, Top, Right, Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PointerInfo
    {
        public uint Type, Id, FrameId;
        public PointerFlags Flags;
        public nint SourceDevice, Window;
        public PointI Pixel, Himetric, PixelRaw, HimetricRaw;
        public uint Time, HistoryCount;
        public int InputData;
        public uint KeyStates;
        public ulong PerformanceCount;
        public uint ButtonChange;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PointerPenInfo
    {
        public PointerInfo Pointer;
        public uint Flags, Mask, Pressure, Rotation;
        public int TiltX, TiltY;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PointerTouchInfo
    {
        public PointerInfo Pointer;
        public uint Flags, Mask;
        public RectangleI Contact, ContactRaw;
        public uint Orientation, Pressure;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct PointerUnion
    {
        [FieldOffset(0)] public PointerPenInfo Pen;
        [FieldOffset(0)] public PointerTouchInfo Touch;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PointerTypeInfo
    {
        public uint Type;
        public PointerUnion Pointer;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern nint CreateSyntheticPointerDevice(uint type, uint count, uint feedback);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool InjectSyntheticPointerInput(nint device, in PointerTypeInfo pointer, uint count);

    [DllImport("user32.dll")]
    private static extern void DestroySyntheticPointerDevice(nint device);
}
