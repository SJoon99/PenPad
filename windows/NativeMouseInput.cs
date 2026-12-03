using System.ComponentModel;
using System.Runtime.InteropServices;

namespace PenPad;

internal sealed class NativeMouseInput : IMouseInput
{
    private const uint MouseType = 0;
    private const uint Motion = 0x0001;
    private const uint LeftDown = 0x0002;
    private const uint LeftUp = 0x0004;
    private const uint Wheel = 0x0800;

    private static readonly int InputSize = Marshal.SizeOf<Input>();
    private static readonly Input[] ClickEvents = [MouseEvent(LeftDown), MouseEvent(LeftUp)];
    private static readonly Input[] ReleaseEvent = [MouseEvent(LeftUp)];
    private readonly Input[] singleEvent = new Input[1];
    private readonly SendInputCall send;
    private bool leftButtonDown;

    internal delegate uint SendInputCall(uint count, Input[] events, int size);

    public NativeMouseInput(SendInputCall? send = null)
    {
        this.send = send ?? SendInput;
    }

    public void Move(short dx, short dy)
    {
        if (dx == 0 && dy == 0)
            return;

        SendSingle(MouseEvent(Motion, dx, dy));
    }

    public void Scroll(short delta)
    {
        if (delta == 0)
            return;

        SendSingle(MouseEvent(Wheel, data: unchecked((uint)delta)));
    }

    public void Click()
    {
        if (leftButtonDown)
            return;

        uint inserted = send(2, ClickEvents, InputSize);
        if (inserted == 2)
            return;

        int error = Marshal.GetLastPInvokeError();
        if (inserted == 1)
        {
            leftButtonDown = true;
            TryReleaseLeftButton();
        }
        throw InputError(error);
    }

    public void SetLeftButton(bool pressed)
    {
        if (leftButtonDown == pressed)
            return;

        SendSingle(MouseEvent(pressed ? LeftDown : LeftUp));
        leftButtonDown = pressed;
    }

    private void TryReleaseLeftButton()
    {
        if (leftButtonDown && send(1, ReleaseEvent, InputSize) == 1)
            leftButtonDown = false;
    }

    private void SendSingle(Input input)
    {
        singleEvent[0] = input;
        if (send(1, singleEvent, InputSize) != 1)
            throw InputError(Marshal.GetLastPInvokeError());
    }

    private static Input MouseEvent(uint flags, int x = 0, int y = 0, uint data = 0)
    {
        return new Input
        {
            Type = MouseType,
            Mouse = new MouseInput { X = x, Y = y, Data = data, Flags = flags },
        };
    }

    private static Win32Exception InputError(int error) =>
        new(error, "Windows가 마우스 입력을 받지 못했습니다.");

    public void Dispose() => TryReleaseLeftButton();

    [StructLayout(LayoutKind.Sequential)]
    internal struct Input
    {
        public uint Type;
        public MouseInput Mouse;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct MouseInput
    {
        public int X, Y;
        public uint Data, Flags, Time;
        public nuint ExtraInfo;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint count, [In] Input[] events, int size);
}
