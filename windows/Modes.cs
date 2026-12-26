using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace SmoothDisplay
{
    // DEVMODEW, display union. Only set resolution and frequency when switching;
    // never copy placement, rotation or device-specific fields from a preset.
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Mode
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name;
        public ushort Spec, Driver, Size, Extra;
        public uint Fields;
        public int X, Y, Orientation, FixedOutput;
        public short Color, Duplex, YRes, TT, Collate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Form;
        public ushort LogPixels;
        public int Bits, Width, Height, Flags, Hz;
        public uint IcmMethod, IcmIntent, Media, Dither, Reserved1, Reserved2, PanWidth, PanHeight;

        public string Resolution { get { return Width + "x" + Height; } }
        public string Key { get { return Resolution + "@" + Hz; } }
        public override string ToString()
        {
            return Width + " × " + Height + "   ·   " + (Hz <= 1 ? "默认刷新率" : Hz + " Hz");
        }
    }

    sealed class Display
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern bool EnumDisplaySettings(string name, int index, ref Mode mode);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int ChangeDisplaySettingsEx(string name, ref Mode mode, IntPtr hwnd, int flags, IntPtr param);

        public readonly string Name;
        public readonly bool Primary;
        public readonly Mode Current;
        public readonly List<Mode> Modes;

        static bool Read(string device, int index, out Mode mode)
        {
            mode = new Mode { Size = (ushort)Marshal.SizeOf(typeof(Mode)) };
            return EnumDisplaySettings(device, index, ref mode);
        }

        public static IEnumerable<Display> All()
        {
            foreach (Screen s in Screen.AllScreens.OrderByDescending(x => x.Primary))
            {
                Mode mode;
                if (Read(s.DeviceName, -1, out mode))
                    yield return new Display(s.DeviceName, s.Primary, mode);
            }
        }

        Display(string name, bool primary, Mode current)
        {
            Name = name;
            Primary = primary;
            Current = current;
            var options = new List<Mode> { current };
            Mode m;
            for (int i = 0; Read(name, i, out m); i++)
                if (m.Bits == current.Bits && m.Orientation == current.Orientation &&
                    m.Width > 0 && m.Height > 0 && (m.Flags & 2) == (current.Flags & 2))
                    options.Add(m);
            Modes = options.OrderBy(x => x.Width).ThenBy(x => x.Height).ThenBy(x => x.Hz)
                .GroupBy(x => x.Key).Select(g => g.First()).ToList();
        }

        public override string ToString() { return Name + (Primary ? "（主显示器）" : "") + "    " + Current; }

        public bool Find(string request, out Mode mode)
        {
            mode = Modes.FirstOrDefault(x => x.Key == request ||
                (x.Resolution == request && x.Hz == Current.Hz));
            return mode.Width != 0;
        }

        int Apply(Mode mode, int flags)
        {
            mode.Fields = 0x80000 | 0x100000 | 0x400000;
            mode.Extra = 0;
            return ChangeDisplaySettingsEx(Name, ref mode, IntPtr.Zero, flags, IntPtr.Zero);
        }

        public bool TrySwitch(Mode target, Func<bool> confirm)
        {
            Mode live;
            if (!Read(Name, -1, out live) || live.Key != Current.Key || live.Orientation != Current.Orientation)
                throw new InvalidOperationException("显示配置已改变。请刷新后重试。");
            if (live.Key == target.Key) return true;
            if (!Modes.Any(m => m.Key == target.Key)) throw new InvalidOperationException("不支持此模式。");
            return Trial(f => Apply(target, f), confirm, () => Apply(live, 0));
        }

        // Test driver support, preview without persistence, then save only after a positive response.
        internal static bool Trial(Func<int, int> apply, Func<bool> confirm, Func<int> restore)
        {
            int code = apply(2); // CDS_TEST
            if (code != 0) throw new InvalidOperationException("驱动未通过模式测试，返回码 " + code);
            code = apply(0);
            if (code != 0) throw new InvalidOperationException("无法预览，返回码 " + code);
            bool saved = false;
            try
            {
                if (!confirm()) return false;
                code = apply(1); // CDS_UPDATEREGISTRY
                if (code != 0) throw new InvalidOperationException("无法保存，返回码 " + code);
                saved = true;
                return true;
            }
            finally
            {
                if (!saved && restore() != 0)
                    throw new InvalidOperationException("恢复原模式失败，请在 Windows 显示设置中还原。");
            }
        }
    }
}
