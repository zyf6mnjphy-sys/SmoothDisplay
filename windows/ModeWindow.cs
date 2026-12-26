using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace SmoothDisplay
{
    sealed partial class Panel
    {
        readonly ComboBox screens = Drop("显示器"), sizes = Drop("分辨率"), rates = Drop("刷新率");
        readonly ModeSlider slider = new ModeSlider("分辨率",0,0,Sky),
            rateSlider = new ModeSlider("刷新率",0,0,Sky);
        readonly DeskSwitch lockRate = new DeskSwitch { Text="锁定当前刷新率", CheckAlign=ContentAlignment.MiddleRight },
            aspect = new DeskSwitch { Text="仅显示相同比例", CheckAlign=ContentAlignment.MiddleRight };
        readonly ListBox favorites = new ListBox {
            IntegralHeight=false, AccessibleName="收藏模式", BorderStyle=BorderStyle.None, BackColor=Desk.Card,
            DrawMode=DrawMode.OwnerDrawFixed, ItemHeight=DeskPage.Px(32)
        };
        DeskPage page;
        DeskCard active, modes, pins;
        DeskButton refresh, favorite, apply, undo, system, remove, use, minus, plus;
        string notice = "";
        bool syncing;

        static ComboBox Drop(string label)
        {
            return new DeskCombo { DropDownStyle=ComboBoxStyle.DropDownList, AccessibleName=label, FormattingEnabled=true };
        }
        static string DeviceName(Display display)
        {
            return (display.Primary ? "主显示器  " : "扩展显示器  ") + display.Name.Replace(@"\\.\DISPLAY","");
        }

        void Setup()
        {
            page = new DeskPage(this,"SmoothDisplay · 显示器管理",824,584,752,550);
            DeskPage.Art(page, (g,w,h) => {
                DeskPage.Title(g,"SmoothDisplay",screens.Items.Count+" 台显示器  ·  模式管理",240);
                Desk.Text(g,notice.Length > 0 ? notice : "应用后有 12 秒确认时间，超时将尝试恢复原模式。",
                    23,h-58,w-306,36,12,notice.Length>0 ? Color.SandyBrown : Desk.Muted);
            });
            screens.Format += (s,e) => {
                var d = e.ListItem as Display;
                if (d != null) e.Value = DeviceName(d)+"   ·   "+Resolution(d.Current);
            };
            rates.Format += (s,e) => { if (e.ListItem is int) e.Value = RefreshName((int)e.ListItem); };
            sizes.Format += (s,e) => { if (e.ListItem is string) e.Value = ((string)e.ListItem).Replace("x"," × "); };
            page.Controls.Add(screens);
            refresh = DeskPage.Button(page,"重新检测",Reload);
            active = DeskPage.Section(page, PaintActive);
            modes = DeskPage.Section(page, PaintModes);
            modes.Controls.AddRange(new Control[]{ sizes, slider, rates, rateSlider, lockRate, aspect });
            minus = DeskPage.Button(modes,"−", () => slider.Value--);
            plus = DeskPage.Button(modes,"+", () => slider.Value++);
            minus.AccessibleName="上一档分辨率";
            plus.AccessibleName="下一档分辨率";
            rateSlider.ValueChanged += delegate {
                if (!syncing && rateSlider.Value < rates.Items.Count) rates.SelectedIndex = rateSlider.Value;
            };
            favorite = DeskPage.Button(modes,"收藏选择",() => {
                Mode m;
                if (!GetSelection(out m)) return;
                if (saved.Remove(Favorite(m))) SaveFavorites();
                else AddFavorite();
            });
            apply = DeskPage.Button(modes,"应用模式",() => { Mode m; if (GetSelection(out m)) Switch(m); },true);
            pins = DeskPage.Section(page,PaintPins);
            pins.Controls.Add(favorites);
            favorites.DrawItem += DrawFavorite;
            favorites.SelectedIndexChanged += delegate { RefreshPreview(); };
            use = DeskPage.Button(pins,"切换",() => { if (favorites.SelectedItem != null) Switch((Mode)favorites.SelectedItem); });
            remove = DeskPage.Button(pins,"移除",DeleteFavorite);
            system = DeskPage.Button(page,"系统缩放设置",() => Process.Start("ms-settings:display"));
            undo = DeskPage.Button(page,"撤销上次切换",() => {
                Mode last;
                if (Selected != null && previous.TryGetValue(Selected.Name,out last)) Switch(last);
            });
            page.Ready(Arrange);
        }

        void Arrange(int w,int h)
        {
            int left = (w-58)*41/100, right=w-left-58, body=h-151;
            int hero=body*55/100, lower=body-hero-14;
            DeskPage.At(screens,w-388,27,246,30);
            DeskPage.At(refresh,w-130,22,108,36);
            DeskPage.At(active,22,80,left,hero);
            DeskPage.At(pins,22,94+hero,left,lower);
            DeskPage.At(favorites,18,53,left-36,lower-69);
            DeskPage.At(use,left-144,11,58,31);
            DeskPage.At(remove,left-78,11,58,31);
            DeskPage.At(modes,left+36,80,right,body);
            int level = (body-188)/2;
            DeskPage.At(sizes,right-216,64,194,30);
            DeskPage.At(minus,21,103,34,32);
            DeskPage.At(plus,right-55,103,34,32);
            DeskPage.At(slider,63,103,right-126,32);
            DeskPage.At(rates,right-216,level+43,194,30);
            DeskPage.At(rateSlider,14,level+82,right-28,32);
            DeskPage.At(lockRate,22,body-165,right-44,34);
            DeskPage.At(aspect,22,body-123,right-44,34);
            DeskPage.At(favorite,22,body-61,132,40);
            DeskPage.At(apply,165,body-61,right-187,40);
            DeskPage.At(undo,w-282,h-56,124,36);
            DeskPage.At(system,w-146,h-56,124,36);
        }

        void RefreshPreview()
        {
            if (syncing) return;
            syncing = true;
            try
            {
                Mode target, last;
                bool selected = GetSelection(out target);
                bool hasPin = favorites.SelectedItem != null;
                bool pinned = selected && saved.Contains(Favorite(target));
                favorite.Text = pinned ? "★ 取消收藏" : "☆ 收藏选择";
                favorite.Enabled = selected;
                favorites.Visible = favorites.Items.Count > 0;
                remove.Visible = use.Visible = favorites.Items.Count > 0;
                remove.Enabled = hasPin;
                use.Enabled = hasPin && Selected != null && Selected.Current.Key != ((Mode)favorites.SelectedItem).Key;
                apply.Enabled = selected && target.Key != Selected.Current.Key && !switching;
                undo.Enabled = Selected != null && previous.TryGetValue(Selected.Name,out last) &&
                    last.Key != Selected.Current.Key && Selected.Modes.Any(x=>x.Key == last.Key);
                minus.Enabled = slider.Value > 0 && selected;
                plus.Enabled = slider.Value < slider.Maximum && selected;
                rateSlider.Maximum = Math.Max(0,rates.Items.Count-1);
                rateSlider.Value = Math.Max(0,rates.SelectedIndex);
                modes.Enabled = Selected != null;
                page.Invalidate(true);
            }
            finally { syncing = false; }
        }

        void PaintActive(Graphics g,int w,int h)
        {
            var d = Selected;
            if (d == null)
            {
                Desk.Text(g,"未发现在线显示器",14,h/2-34,w-28,29,17,Desk.Ink,true,1);
                Desk.Text(g,"连接后点击右上方「重新检测」",14,h/2,w-28,24,12,Desk.Muted,false,1);
                return;
            }
            var m = d.Current;
            Desk.Text(g,DeviceName(d),18,12,w-126,26,13,Desk.Ink,true);
            Desk.Box(g,w-90,14,71,23,11,Color.FromArgb(25,Desk.Green));
            Desk.Text(g,"正在使用",w-90,14,71,23,12,Desk.Green,false,1);
            Monitor(new TrayPanel(g,false,null,Point.Empty,-1),m,26,45,w-52,h-117);
            Desk.Text(g,Resolution(m),16,h-65,w-32,31,22,Desk.Ink,true,1);
            Desk.Text(g,RefreshName(m.Hz),16,h-35,w-32,22,14,Sky,true,1);
        }

        void PaintModes(Graphics g,int w,int h)
        {
            Mode selection;
            bool valid = GetSelection(out selection);
            bool pending = valid && selection.Key != Selected.Current.Key;
            Desk.Text(g,pending ? "待应用" : "显示模式",21,13,105,30,16,Desk.Ink,true);
            Desk.Text(g,valid ? selection.ToString() : "无可用模式",128,12,w-149,32,14,
                pending ? Sky : Desk.Muted,pending,2);
            Desk.Box(g,21,50,w-42,1,0,Desk.Rim);
            int level = (h-188)/2;
            Desk.Text(g,"分辨率",22,60,74,32,14,Desk.Ink,true);
            Desk.Text(g,sizes.Items.Count+" 档",91,60,w-313,32,12,Desk.Muted);
            Desk.Text(g,"刷新率",22,level+39,74,32,14,Desk.Ink,true);
            Desk.Text(g,rates.Items.Count+" 档",91,level+39,w-313,32,12,Desk.Muted);
            Desk.Box(g,21,h-178,w-42,1,0,Desk.Rim);
        }

        void PaintPins(Graphics g,int w,int h)
        {
            Desk.Text(g,"收藏模式",18,11,w-168,31,15,Desk.Ink,true);
            if (favorites.Items.Count != 0) return;
            int center = (h+40)/2;
            Desk.Text(g,"☆",0,center-44,w,40,30,Sky,false,1);
            Desk.Text(g,"尚未收藏模式",12,center-3,w-24,23,13,Desk.Ink,true,1);
            Desk.Text(g,"选择分辨率和刷新率后点击收藏",12,center+21,w-24,20,12,Desk.Muted,false,1);
        }

        void DrawFavorite(object sender,DrawItemEventArgs e)
        {
            if (e.Index<0 || e.Index>=favorites.Items.Count) return;
            var mode=(Mode)favorites.Items[e.Index];
            bool selected=(e.State & DrawItemState.Selected)!=0;
            int width=(int)Math.Round(e.Bounds.Width/DeskPage.Unit);
            var g=e.Graphics;
            var state=g.Save();
            g.TranslateTransform(e.Bounds.Left,e.Bounds.Top);
            g.ScaleTransform(DeskPage.Unit,DeskPage.Unit);
            Desk.Box(g,0,0,width,32,0,Desk.Card);
            Desk.Box(g,0,1,width-1,29,7,selected ? Color.FromArgb(51,75,103) : Desk.Bg);
            bool active=Selected!=null && mode.Key==Selected.Current.Key;
            Desk.Text(g,active ? "✓" : "★",5,0,22,32,12,active ? Desk.Green : Sky,false,1);
            Desk.Text(g,Resolution(mode),32,0,width-118,32,12,Desk.Ink);
            Desk.Text(g,RefreshName(mode.Hz),width-87,0,77,32,12,selected ? Sky : Desk.Muted,false,2);
            g.Restore(state);
        }
    }

    // Only an explicit Keep before the deadline can persist a trial mode.
    // Escape, closing the window and timeout all return to the previous mode.
    sealed class ModeDialog : Form
    {
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly Timer timer = new Timer { Interval=125 };
        internal bool InTime { get { return clock.Elapsed.TotalSeconds < 12; } }

        internal ModeDialog(Display display, Mode chosen)
        {
            TopMost = true;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            var page = new DeskPage(this,"SmoothDisplay · 模式确认",466,265,448,254);
            DeskPage.Art(page,(g,w,h) => {
                DeskPage.Title(g,"保留新的显示模式？","未确认时会自动恢复原模式",w-106);
            });
            var card = DeskPage.Section(page, (g,w,h) => {
                double left = Math.Max(0,12-clock.Elapsed.TotalSeconds);
                int y = h/2;
                using (var track = new Pen(Desk.Rim,5))
                using (var pen = new Pen(left > 4 ? Desk.Accent : Color.SandyBrown,5) {StartCap=LineCap.Round,EndCap=LineCap.Round})
                {
                    g.DrawEllipse(track,21,y-30,60,60);
                    g.DrawArc(pen,21,y-30,60,60,-90,(float)(left*30));
                }
                Desk.Text(g,Math.Ceiling(left)+"s",17,y-18,68,36,19,Desk.Ink,true,1);
                Desk.Text(g,"试用",100,y-32,51,30,12,Desk.Muted);
                Desk.Text(g,chosen.ToString(),154,y-32,w-163,30,15,Desk.Ink,true);
                Desk.Text(g,"恢复至",100,y+2,51,30,12,Desk.Muted);
                Desk.Text(g,display.Current.ToString(),154,y+2,w-163,30,14,Desk.Muted);
            });
            var revert = DeskPage.Button(page,"立即恢复",() => DialogResult = DialogResult.Cancel);
            var keep = DeskPage.Button(page,"保留更改",() => DialogResult = InTime ? DialogResult.Yes : DialogResult.Cancel,true);
            CancelButton = revert;
            ActiveControl = revert;
            page.Ready((w,h) => {
                DeskPage.At(card,22,81,w-44,h-163);
                DeskPage.At(revert,22,h-61,(w-54)/2,39);
                DeskPage.At(keep,(w+10)/2,h-61,(w-54)/2,39);
            });
            timer.Tick += delegate {
                if (!InTime) DialogResult = DialogResult.Cancel;
                card.Invalidate();
            };
            Shown += delegate { timer.Start(); };
            Disposed += delegate { timer.Dispose(); };
        }
    }
}
