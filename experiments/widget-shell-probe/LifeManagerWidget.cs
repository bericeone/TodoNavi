using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;

internal enum WidgetHostMode {
  Standalone,
  LegacyReparent,
}

internal sealed class LifeManagerWidget : Form {
  private const long WsChild = 0x40000000;
  private const long WsPopup = 0x80000000;
  private const long WsOverlappedWindow = 0x00CF0000;
  private const uint SwpFrameChanged = 0x0020;
  private const uint SwpShowWindow = 0x0040;
  private const uint SwpNoActivate = 0x0010;
  private const uint RdwInvalidate = 0x0001;
  private const uint RdwErase = 0x0004;
  private const uint RdwAllChildren = 0x0080;
  private const uint RdwUpdateNow = 0x0100;
  private static readonly nint HwndTop = 0;

  private readonly LifeManagerWidgetRepository repository;
  private readonly string? appExe;
  private readonly WidgetPalette palette;
  private readonly WidgetHostMode hostMode;
  private readonly WidgetRenderDiagnostics renderDiagnostics;
  private readonly nint shellParent;
  private readonly Native.Point shellPosition;
  private readonly BufferedFlowLayoutPanel taskList = new();
  private readonly Label status = new();
  private readonly Button addButton = new();
  private readonly Button refreshButton = new();
  private readonly Button openButton = new();
  private readonly Button closeButton = new();
  private bool busy;

  internal LifeManagerWidget(
      LifeManagerWidgetRepository repository, string? appExe,
      bool lightTheme, WidgetHostMode hostMode, bool diagnostics) {
    this.repository = repository;
    this.appExe = appExe;
    this.hostMode = hostMode;
    palette = lightTheme ? WidgetPalette.Light : WidgetPalette.Dark;
    renderDiagnostics = new WidgetRenderDiagnostics(diagnostics);
    if (hostMode == WidgetHostMode.LegacyReparent) {
      (shellParent, shellPosition) = ResolveDesktopIconHost();
    }
    Text = WidgetLoc.Tr("Todorbit Desktop Widget", "Todorbit 桌面小组件");
    FormBorderStyle = hostMode == WidgetHostMode.Standalone
      ? FormBorderStyle.FixedSingle
      : FormBorderStyle.None;
    StartPosition = FormStartPosition.Manual;
    ClientSize = new Size(376, 460);
    BackColor = palette.Background;
    ForeColor = palette.Foreground;
    ShowInTaskbar = hostMode == WidgetHostMode.Standalone;
    MaximizeBox = false;
    Font = new Font(WidgetLoc.FontFamily, 9.5f);
    Padding = new Padding(16);
    SetStyle(ControlStyles.UserPaint |
      ControlStyles.AllPaintingInWmPaint |
      ControlStyles.OptimizedDoubleBuffer |
      ControlStyles.ResizeRedraw, true);

    var header = new Label {
      Text = "Todorbit",
      Font = new Font(WidgetLoc.SemiboldFontFamily, 15, FontStyle.Bold),
      ForeColor = palette.Foreground,
      Location = new Point(16, 14),
      Size = new Size(170, 30),
    };
    var date = new Label {
      Text = WidgetLoc.IsZh
        ? DateTime.Now.ToString("M月d日 dddd", WidgetLoc.Culture)
        : DateTime.Now.ToString("dddd, MMM d", WidgetLoc.Culture),
      ForeColor = palette.Muted,
      Location = new Point(17, 44),
      Size = new Size(180, 22),
    };
    ConfigureHeaderButton(refreshButton, WidgetLoc.Tr("Refresh", "刷新"), 190, 64, palette);
    ConfigureHeaderButton(openButton, WidgetLoc.Tr("Open", "打开"), 258, 48, palette);
    ConfigureHeaderButton(closeButton, WidgetLoc.Tr("Close", "关闭"), 310, 50, palette);
    refreshButton.Click += (_, _) => RefreshTasks();
    openButton.Click += (_, _) => OpenMainApp();
    closeButton.Click += (_, _) => Close();

    taskList.Location = new Point(16, 82);
    taskList.Size = new Size(344, 302);
    taskList.FlowDirection = FlowDirection.TopDown;
    taskList.WrapContents = false;
    taskList.AutoScroll = true;
    taskList.BackColor = palette.Panel;
    taskList.Padding = new Padding(7);

    addButton.Text = WidgetLoc.Tr("+  Add a task for today", "+  添加今日任务");
    addButton.Location = new Point(16, 397);
    addButton.Size = new Size(344, 40);
    addButton.FlatStyle = FlatStyle.Flat;
    addButton.FlatAppearance.BorderColor = palette.AccentBorder;
    addButton.BackColor = palette.Accent;
    addButton.ForeColor = WidgetEditorStyle.OnAccent(palette);
    addButton.Font = new Font(WidgetLoc.SemiboldFontFamily, 10, FontStyle.Bold);
    addButton.Click += (_, _) => OpenQuickAdd();

    status.Location = new Point(16, 439);
    status.Size = new Size(344, 18);
    status.ForeColor = palette.Muted;
    status.Font = new Font(WidgetLoc.FontFamily, 8);
    status.TextAlign = ContentAlignment.MiddleCenter;

    Controls.AddRange([
      header, date, refreshButton, openButton, closeButton,
      taskList, addButton, status,
    ]);
  }

  protected override void OnShown(EventArgs eventArgs) {
    base.OnShown(eventArgs);
    if (hostMode == WidgetHostMode.LegacyReparent &&
        !AttachToDesktopIconHostLegacy()) {
      MessageBox.Show(
        WidgetLoc.Tr("Explorer's desktop icon host was not available. The widget was not attached.", "资源管理器桌面图标宿主不可用，无法挂载小组件。"),
        WidgetLoc.Tr("Todorbit widget", "Todorbit 小组件"), MessageBoxButtons.OK, MessageBoxIcon.Error);
      Close();
      return;
    }
    RefreshTasks();
    PresentChanges("shown");
    renderDiagnostics.Snapshot(this, "shown");
  }

  protected override void OnHandleCreated(EventArgs eventArgs) {
    base.OnHandleCreated(eventArgs);
    renderDiagnostics.Snapshot(this, "handle-created");
  }

  protected override void WndProc(ref Message message) {
    renderDiagnostics.Message(this, message.Msg);
    base.WndProc(ref message);
  }

  protected override void OnPaint(PaintEventArgs eventArgs) {
    base.OnPaint(eventArgs);
    using var border = new Pen(palette.Border);
    eventArgs.Graphics.DrawRectangle(border, 0, 0,
      ClientSize.Width - 1, ClientSize.Height - 1);
  }

  private static (nint Parent, Native.Point Position) ResolveDesktopIconHost() {
    var shell = Native.GetShellWindow();
    if (shell == 0 || Native.ClassName(shell) != "Progman" ||
        !Native.IsWindowVisible(shell)) {
      throw new InvalidOperationException(
        "Explorer's visible Progman shell window is unavailable.");
    }
    var desktopIconHost = Native.GetWindow(shell, 5u);
    if (desktopIconHost == 0 ||
        Native.ClassName(desktopIconHost) != "SHELLDLL_DefView" ||
        !Native.IsWindow(desktopIconHost)) {
      throw new InvalidOperationException(
        "Explorer's desktop icon host is unavailable.");
    }

    var primary = Screen.PrimaryScreen?.WorkingArea;
    if (primary is null) {
      throw new InvalidOperationException("No primary display is available.");
    }
    var screenPoint = new Native.Point {
      X = primary.Value.Right - 376 - 24,
      Y = primary.Value.Top + 24,
    };
    if (!Native.ScreenToClient(desktopIconHost, ref screenPoint)) {
      throw new InvalidOperationException(
        "The widget position could not be mapped into Explorer coordinates.");
    }
    return (desktopIconHost, screenPoint);
  }

  private bool AttachToDesktopIconHostLegacy() {
    var originalStyle = Native.GetWindowLongPtr(Handle, -16);
    var childStyle =
      (originalStyle.ToInt64() & ~(WsPopup | WsOverlappedWindow)) | WsChild;
    Native.SetWindowLongPtr(Handle, -16, (nint)childStyle);
    Native.SetParent(Handle, shellParent);
    if (Native.GetParent(Handle) != shellParent) {
      Native.SetWindowLongPtr(Handle, -16, originalStyle);
      return false;
    }
    return Native.SetWindowPos(Handle, HwndTop,
      shellPosition.X, shellPosition.Y,
      ClientSize.Width, ClientSize.Height,
      SwpFrameChanged | SwpShowWindow | SwpNoActivate);
  }

  private void RefreshTasks() {
    if (busy) return;
    RunAction(() => {
      var tasks = repository.LoadTasks(DateTime.Now);
      taskList.SuspendLayout();
      try {
        while (taskList.Controls.Count > 0) {
          taskList.Controls[0].Dispose();
        }
        if (tasks.Count == 0) {
          taskList.Controls.Add(new Label {
            Text = WidgetLoc.Tr("Nothing due today\nYour Inbox is clear.", "今天暂无到期任务\n收件箱已清空。"),
            TextAlign = ContentAlignment.MiddleCenter,
            ForeColor = palette.Muted,
            Font = new Font(WidgetLoc.FontFamily, 10),
            Size = new Size(330, 260),
          });
        } else {
          foreach (var task in tasks) taskList.Controls.Add(TaskRow(task));
        }
      } finally {
        taskList.ResumeLayout();
      }
      status.Text = WidgetLoc.Tr(
        $"Updated {DateTime.Now.ToString("h:mm tt", WidgetLoc.Culture)}",
        $"更新于 {DateTime.Now.ToString("HH:mm", WidgetLoc.Culture)}");
      PresentChanges("tasks-refreshed");
    });
  }

  private Control TaskRow(WidgetTask task) {
    var row = new Panel {
      Size = new Size(316, 46),
      Margin = new Padding(0, 0, 0, 5),
      BackColor = palette.Row,
    };
    var checkbox = new CheckBox {
      Location = new Point(9, 12),
      Size = new Size(24, 24),
      FlatStyle = FlatStyle.Flat,
      Cursor = Cursors.Hand,
      AccessibleName = WidgetLoc.Tr($"Complete {task.Title}", $"完成 {task.Title}"),
    };
    var title = new Label {
      Text = task.Title,
      AutoEllipsis = true,
      Location = new Point(38, 8),
      Size = new Size(267, 31),
      TextAlign = ContentAlignment.MiddleLeft,
      ForeColor = palette.Foreground,
    };
    checkbox.CheckedChanged += (_, _) => {
      if (!checkbox.Checked) return;
      RunAction(() => repository.CompleteTask(task.Id));
      RefreshTasks();
    };
    row.Controls.AddRange([checkbox, title]);
    return row;
  }

  private void OpenQuickAdd() {
    using var dialog = new QuickAddDialog(palette);
    var popupPoint = PointToScreen(new Point(8, ClientSize.Height + 8));
    var working = Screen.FromPoint(popupPoint).WorkingArea;
    dialog.Location = new Point(
      Math.Clamp(popupPoint.X, working.Left, working.Right - dialog.Width),
      Math.Clamp(popupPoint.Y, working.Top, working.Bottom - dialog.Height));
    if (dialog.ShowDialog() != DialogResult.OK) return;
    RunAction(() => repository.AddTask(dialog.TaskTitle, DateTime.Now));
    RefreshTasks();
  }

  private void OpenMainApp() {
    try {
      var path = ResolveMainApp();
      Process.Start(new ProcessStartInfo(path) { UseShellExecute = false });
      status.Text = WidgetLoc.Tr("Main app opened", "已打开主程序");
    } catch (Exception error) {
      ShowError(WidgetLoc.FailureMessage(error, "Could not open Todorbit.", "无法打开 Todorbit。"));
    }
  }

  private string ResolveMainApp() {
    if (!string.IsNullOrWhiteSpace(appExe) && File.Exists(appExe)) {
      return Path.GetFullPath(appExe);
    }
    var sibling = Path.Combine(AppContext.BaseDirectory, "Todorbit.exe");
    if (File.Exists(sibling)) return sibling;
    throw WidgetLoc.UserError(new FileNotFoundException(WidgetLoc.Tr(
      "Pass --app-exe PATH when the main executable is not beside the widget.",
      "当主程序不在小组件同级目录时，请通过 --app-exe PATH 指定路径。")));
  }

  private void RunAction(Action action) {
    if (busy) return;
    busy = true;
    SetControlsEnabled(false);
    try {
      action();
    } catch (Exception error) {
      ShowError(WidgetLoc.FailureMessage(error, "The widget action failed.", "小组件操作失败。"));
    } finally {
      busy = false;
      SetControlsEnabled(true);
    }
  }

  private void SetControlsEnabled(bool enabled) {
    addButton.Enabled = enabled;
    refreshButton.Enabled = enabled;
    openButton.Enabled = enabled;
  }

  private void PresentChanges(string reason) {
    if (!IsHandleCreated) return;
    Native.RedrawWindow(Handle, 0, 0,
      RdwInvalidate | RdwErase | RdwAllChildren | RdwUpdateNow);
    renderDiagnostics.Snapshot(this, reason);
  }

  private void ShowError(string message) {
    status.Text = WidgetLoc.Tr("Action failed", "操作失败");
    MessageBox.Show(message, WidgetLoc.Tr("Todorbit widget", "Todorbit 小组件"),
      MessageBoxButtons.OK, MessageBoxIcon.Error);
  }

  private static void ConfigureHeaderButton(
      Button button, string text, int x, int width, WidgetPalette palette) {
    button.Text = text;
    button.Location = new Point(x, 17);
    button.Size = new Size(width, 30);
    button.FlatStyle = FlatStyle.Flat;
    button.FlatAppearance.BorderSize = 0;
    button.BackColor = palette.Row;
    button.ForeColor = palette.Foreground;
    button.Font = new Font(WidgetLoc.FontFamily, 8);
  }


  protected override void Dispose(bool disposing) {
    if (disposing) renderDiagnostics.Dispose();
    base.Dispose(disposing);
  }
}

internal sealed class BufferedFlowLayoutPanel : FlowLayoutPanel {
  internal BufferedFlowLayoutPanel() {
    DoubleBuffered = true;
    SetStyle(ControlStyles.AllPaintingInWmPaint |
      ControlStyles.OptimizedDoubleBuffer |
      ControlStyles.ResizeRedraw, true);
  }
}

internal sealed class QuickAddDialog : Form {
  private readonly TextBox editor = new();
  internal string TaskTitle => editor.Text.Trim();

  internal QuickAddDialog(WidgetPalette palette) {
    Text = WidgetLoc.Tr("Quick Add - Todorbit", "快速添加 - Todorbit");
    FormBorderStyle = FormBorderStyle.FixedDialog;
    StartPosition = FormStartPosition.Manual;
    ClientSize = new Size(376, 142);
    MaximizeBox = false;
    MinimizeBox = false;
    ShowInTaskbar = true;
    BackColor = palette.Background;
    ForeColor = palette.Foreground;
    Font = new Font(WidgetLoc.FontFamily, 9.5f);

    var label = new Label {
      Text = WidgetLoc.Tr("Add a task for today", "添加今日任务"),
      Location = new Point(14, 13),
      Size = new Size(340, 22),
    };
    editor.Location = new Point(14, 40);
    editor.Size = new Size(346, 28);
    editor.PlaceholderText = WidgetLoc.Tr("What needs to be done?", "需要做什么？");
    editor.BackColor = palette.Panel;
    editor.ForeColor = palette.Foreground;

    var add = new Button {
      Text = WidgetLoc.Tr("Add task", "添加任务"),
      DialogResult = DialogResult.OK,
      Location = new Point(254, 88),
      Size = new Size(106, 36),
      BackColor = palette.Accent,
      ForeColor = Color.White,
      FlatStyle = FlatStyle.Flat,
    };
    var cancel = new Button {
      Text = WidgetLoc.Tr("Cancel", "取消"),
      DialogResult = DialogResult.Cancel,
      Location = new Point(144, 88),
      Size = new Size(102, 36),
      FlatStyle = FlatStyle.Flat,
      ForeColor = palette.Foreground,
    };
    AcceptButton = add;
    CancelButton = cancel;
    Controls.AddRange([label, editor, cancel, add]);
  }

  protected override void OnShown(EventArgs eventArgs) {
    base.OnShown(eventArgs);
    Activate();
    editor.Focus();
  }

  protected override void OnFormClosing(FormClosingEventArgs eventArgs) {
    if (DialogResult == DialogResult.OK && TaskTitle.Length == 0) {
      eventArgs.Cancel = true;
      System.Media.SystemSounds.Beep.Play();
      editor.Focus();
    }
    base.OnFormClosing(eventArgs);
  }
}

internal sealed record WidgetPalette(
  Color Background,
  Color Foreground,
  Color Muted,
  Color Panel,
  Color Row,
  Color Accent,
  Color AccentBorder,
  Color Border,
  Color Error
) {
  internal static WidgetPalette FromCustom(
      Dictionary<string, string>? colors, WidgetPalette fallback) {
    if (colors == null) return fallback;
    try {
      Color Read(string key) {
        if (!colors.TryGetValue(key, out var text) ||
            !System.Text.RegularExpressions.Regex.IsMatch(text, "^#[0-9A-Fa-f]{6}$"))
          throw new FormatException();
        return ColorTranslator.FromHtml(text);
      }
      var background = Read("background");
      var surface = Read("surface");
      var accent = Read("accent");
      var foreground = Read("primaryText");
      var muted = Read("secondaryText");
      var border = Read("border");
      var error = colors.ContainsKey("error") ? Read("error") : fallback.Error;
      return new WidgetPalette(background, foreground, muted, surface,
        surface, accent, accent, border, error);
    } catch (FormatException) {
      return fallback;
    }
  }
  // Default dark palette: onetake `tabletop` dark (warm charcoal + vermilion).
  internal static WidgetPalette Dark { get; } = new(
    Color.FromArgb(0x16, 0x15, 0x13), Color.FromArgb(0xF2, 0xEF, 0xE9),
    Color.FromArgb(0xA3, 0x9E, 0x94), Color.FromArgb(0x21, 0x1F, 0x1C),
    Color.FromArgb(0x21, 0x1F, 0x1C), Color.FromArgb(0xFF, 0x6B, 0x4A),
    Color.FromArgb(0xFF, 0x6B, 0x4A), Color.FromArgb(0x36, 0x33, 0x2E),
    Color.FromArgb(0xFF, 0x7A, 0x7A));

  // Default light palette: onetake `tabletop` (warm stone + crisp ink + vermilion).
  internal static WidgetPalette Light { get; } = new(
    Color.FromArgb(0xF2, 0xEF, 0xE9), Color.FromArgb(0x1B, 0x1A, 0x18),
    Color.FromArgb(0x6D, 0x69, 0x60), Color.White,
    Color.White, Color.FromArgb(0xD4, 0x40, 0x1F),
    Color.FromArgb(0xD4, 0x40, 0x1F), Color.FromArgb(0xD5, 0xD0, 0xC6),
    Color.FromArgb(0xC4, 0x32, 0x2B));
}
