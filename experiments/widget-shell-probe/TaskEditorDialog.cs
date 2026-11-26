using System.Globalization;

internal sealed class TaskEditorDialog : Form {
  private readonly LifeManagerWidgetRepository repository;
  private readonly WidgetTask original;
  private readonly WidgetPalette palette;
  private readonly IReadOnlyList<WidgetChoice> projects;
  private readonly WidgetEditorScrollPanel content;
  private readonly Panel footer = new();
  private readonly WidgetTextInput title;
  private readonly WidgetTextInput notes;
  private readonly WidgetChoiceBox category;
  private readonly WidgetChoiceBox project;
  private readonly WidgetChoiceBox status;
  private readonly WidgetChoiceBox priority;
  private readonly WidgetDateInput scheduled;
  private readonly WidgetDateInput deadline;
  private readonly Label heading;
  private readonly Label scheduleHeading;
  private readonly Label organizationHeading;
  private readonly Label statusHeading;
  private readonly Label titleLabel;
  private readonly Label notesLabel;
  private readonly Label scheduledLabel;
  private readonly Label deadlineLabel;
  private readonly Label categoryLabel;
  private readonly Label projectLabel;
  private readonly Label statusLabel;
  private readonly Label priorityLabel;
  private readonly Label feedback;
  private readonly Button full;
  private readonly Button cancel;
  private readonly Button save;
  internal bool OpenFullDetails { get; private set; }
  internal bool IsStacked =>
    content.ClientSize.Width - WidgetEditorStyle.Margin * 2 < 430;
  internal int ContentHeight => content.ContentHeight;

  internal TaskEditorDialog(LifeManagerWidgetRepository repository,
      WidgetTask task, WidgetPalette palette) {
    this.repository = repository;
    original = task;
    this.palette = palette;
    projects = repository.LoadProjects();
    content = new WidgetEditorScrollPanel(palette);
    Text = WidgetLoc.Tr("Edit task - Todorbit", "编辑任务 - Todorbit");
    FormBorderStyle = FormBorderStyle.Sizable;
    StartPosition = FormStartPosition.Manual;
    ClientSize = new Size(550, 570);
    MinimumSize = new Size(360, 340);
    AutoScaleMode = AutoScaleMode.Dpi;
    MaximizeBox = false;
    MinimizeBox = false;
    ShowInTaskbar = true;
    BackColor = palette.Background;
    ForeColor = palette.Foreground;
    Font = new Font(WidgetLoc.FontFamily, 9.5f);

    title = new WidgetTextInput(palette, WidgetLoc.Tr("Task title", "任务标题")) { Value = task.Title };
    notes = new WidgetTextInput(palette, WidgetLoc.Tr("Task notes", "任务备注"), true) { Value = task.Notes };
    scheduled = new WidgetDateInput(palette, WidgetLoc.Tr("Scheduled day", "计划日期"), task.ScheduledDate);
    deadline = new WidgetDateInput(palette, WidgetLoc.Tr("Deadline", "截止日期"), task.DeadlineDate);
    category = new WidgetChoiceBox(palette, WidgetLoc.Tr("Task category", "任务分类"));
    project = new WidgetChoiceBox(palette, WidgetLoc.Tr("Task project", "所属项目"));
    status = new WidgetChoiceBox(palette, WidgetLoc.Tr("Task status", "任务状态"));
    priority = new WidgetChoiceBox(palette, WidgetLoc.Tr("Task priority", "优先级"));

    category.SetChoices(
      new[] { (WidgetLoc.Tr("None / Inbox", "无 / 收件箱"), "") }.Concat(repository.LoadCategories()
        .Select(item => (item.Name, item.Id))), task.CategoryId);
    category.ValueChanged += (_, _) => PopulateProjects(null);
    PopulateProjects(task.ProjectId);
    status.SetChoices([
      (WidgetLoc.Tr("Not started", "未开始"), "notStarted"),
      (WidgetLoc.Tr("In progress", "进行中"), "inProgress"),
      (WidgetLoc.Tr("Waiting", "等待中"), "waiting"),
      (WidgetLoc.Tr("On hold", "搁置"), "onHold"),
      (WidgetLoc.Tr("Completed", "已完成"), "completed"),
      (WidgetLoc.Tr("Cancelled", "已取消"), "cancelled"),
    ], task.Status);
    priority.SetChoices([
      (WidgetLoc.Tr("None", "无"), "0"),
      (WidgetLoc.Tr("Low", "低"), "1"),
      (WidgetLoc.Tr("Medium", "中"), "2"),
      (WidgetLoc.Tr("High", "高"), "3"),
    ], task.Priority.ToString(CultureInfo.InvariantCulture));

    heading = Heading(WidgetLoc.Tr("Task details", "任务详情"), 15);
    scheduleHeading = Heading(WidgetLoc.Tr("Schedule", "日程安排"));
    organizationHeading = Heading(WidgetLoc.Tr("Organization", "分类与项目"));
    statusHeading = Heading(WidgetLoc.Tr("Status and priority", "状态与优先级"));
    titleLabel = FieldLabel(WidgetLoc.Tr("Title *", "标题 *"));
    notesLabel = FieldLabel(WidgetLoc.Tr("Notes", "备注"));
    scheduledLabel = FieldLabel(WidgetLoc.Tr("Scheduled day", "计划日期"));
    deadlineLabel = FieldLabel(WidgetLoc.Tr("Deadline", "截止日期"));
    categoryLabel = FieldLabel(WidgetLoc.Tr("Category", "分类"));
    projectLabel = FieldLabel(WidgetLoc.Tr("Project", "项目"));
    statusLabel = FieldLabel(WidgetLoc.Tr("Status", "状态"));
    priorityLabel = FieldLabel(WidgetLoc.Tr("Priority", "优先级"));
    content.BackColor = palette.Background;
    content.Controls.AddRange([
      heading, titleLabel, title, notesLabel, notes,
      scheduleHeading, scheduledLabel, scheduled, deadlineLabel, deadline,
      organizationHeading, categoryLabel, category, projectLabel, project,
      statusHeading, statusLabel, status, priorityLabel, priority,
    ]);

    footer.Height = 64;
    footer.BackColor = palette.Background;
    feedback = new Label {
      ForeColor = WidgetEditorStyle.Error(palette),
      AutoEllipsis = true,
      TextAlign = ContentAlignment.MiddleLeft,
      Visible = false,
    };
    full = WidgetEditorStyle.Button(WidgetLoc.Tr("Open full details", "打开完整详情"), palette);
    full.Click += (_, _) => {
      OpenFullDetails = true;
      DialogResult = DialogResult.Cancel;
      Close();
    };
    cancel = WidgetEditorStyle.Button(WidgetLoc.Tr("Cancel", "取消"), palette);
    cancel.DialogResult = DialogResult.Cancel;
    save = WidgetEditorStyle.Button(WidgetLoc.Tr("Save", "保存"), palette, true);
    save.Click += (_, _) => SaveTask();
    footer.Controls.AddRange([feedback, full, cancel, save]);
    Controls.Add(content);
    Controls.Add(footer);
    footer.Dock = DockStyle.Bottom;
    content.Dock = DockStyle.Fill;
    AcceptButton = save;
    CancelButton = cancel;
    content.Resize += (_, _) => LayoutContent();
    content.ScrollChanged += (_, _) => LayoutContent();
    MouseWheel += (_, e) => content.ScrollBy(-e.Delta / 120 * 58);
    foreach (Control child in content.Controls) {
      child.MouseWheel += (_, e) => content.ScrollBy(-e.Delta / 120 * 58);
    }
    foreach (Control field in new Control[] { title, notes, scheduled,
        deadline, category, project, status, priority }) {
      field.Enter += (_, _) => EnsureVisible(field);
    }
    footer.Resize += (_, _) => LayoutFooter();
    Shown += (_, _) => {
      var working = Screen.FromControl(this).WorkingArea;
      Height = Math.Min(Height, Math.Max(MinimumSize.Height, working.Height - 40));
      WidgetEditorStyle.ApplyCaption(this, palette);
      LayoutContent();
      LayoutFooter();
      title.FocusEditor(true);
    };
    LayoutContent();
    LayoutFooter();
  }

  private Label Heading(string value, float size = 10f) => new() {
    Text = value,
    ForeColor = palette.Foreground,
    Font = new Font(WidgetLoc.SemiboldFontFamily, size, FontStyle.Bold),
    AutoEllipsis = true,
  };

  private Label FieldLabel(string value) => new() {
    Text = value,
    ForeColor = palette.Muted,
    Font = new Font(WidgetLoc.FontFamily, 9f),
    AutoEllipsis = true,
  };

  private void PopulateProjects(string? selected) {
    var categoryId = category.Value;
    project.SetChoices(
      new[] { (WidgetLoc.Tr("None", "无"), "") }.Concat(projects
        .Where(item => item.ParentId == categoryId)
        .Select(item => (item.Name, item.Id))), selected);
    project.Enabled = categoryId != null;
  }

  private void LayoutContent() {
    if (content.IsDisposed || content.ClientSize.Width < 1) return;
    content.SuspendLayout();
    var left = WidgetEditorStyle.Margin;
    var width = Math.Max(200, content.ClientSize.Width - left * 2 -
      (content.Scrollable ? 12 : 0));
    var stacked = IsStacked;
    var columnWidth = stacked ? width : (width - WidgetEditorStyle.Gap) / 2;
    var right = left + columnWidth + WidgetEditorStyle.Gap;
    var y = 16;
    var scroll = content.ScrollOffset;
    heading.SetBounds(left, y - scroll, width, 32); y += 38;
    PlaceField(titleLabel, title, left, y - scroll, width, 36); y += 59;
    PlaceField(notesLabel, notes, left, y - scroll, width, 70); y += 93;
    scheduleHeading.SetBounds(left, y - scroll, width, 24); y += 29;
    PlaceField(scheduledLabel, scheduled, left, y - scroll, columnWidth, 36);
    if (stacked) {
      y += 61;
      PlaceField(deadlineLabel, deadline, left, y - scroll, width, 36);
    } else PlaceField(deadlineLabel, deadline, right, y - scroll, columnWidth, 36);
    y += 68;
    organizationHeading.SetBounds(left, y - scroll, width, 24); y += 29;
    PlaceField(categoryLabel, category, left, y - scroll, columnWidth, 36);
    if (stacked) {
      y += 61;
      PlaceField(projectLabel, project, left, y - scroll, width, 36);
    } else PlaceField(projectLabel, project, right, y - scroll, columnWidth, 36);
    y += 68;
    statusHeading.SetBounds(left, y - scroll, width, 24); y += 29;
    PlaceField(statusLabel, status, left, y - scroll, columnWidth, 36);
    if (stacked) {
      y += 61;
      PlaceField(priorityLabel, priority, left, y - scroll, width, 36);
    } else PlaceField(priorityLabel, priority, right, y - scroll, columnWidth, 36);
    y += 73;
    var previousScrollable = content.Scrollable;
    content.SetContentHeight(y);
    content.ResumeLayout();
    if (scroll != content.ScrollOffset || previousScrollable != content.Scrollable)
      LayoutContent();
  }

  private static void PlaceField(Label label, Control input,
      int x, int y, int width, int height) {
    label.SetBounds(x, y, width, 19);
    input.SetBounds(x, y + 20, width, height);
  }

  private void EnsureVisible(Control field) {
    var top = field.Top + content.ScrollOffset;
    if (field.Top < 8) content.ScrollTo(Math.Max(0, top - 24));
    else if (field.Bottom > content.ClientSize.Height - 8) {
      content.ScrollTo(top + field.Height - content.ClientSize.Height + 24);
    }
  }

  private void LayoutFooter() {
    var width = footer.ClientSize.Width;
    var narrow = width < 450;
    footer.Height = narrow ? 97 : 64;
    feedback.SetBounds(20, 0, width - 40, 20);
    if (narrow) {
      full.SetBounds(20, 21, Math.Max(145, width - 40), 31);
      cancel.SetBounds(width - 208, 56, 88, 34);
      save.SetBounds(width - 112, 56, 92, 34);
    } else {
      full.SetBounds(20, 23, 150, 34);
      cancel.SetBounds(width - 208, 23, 88, 34);
      save.SetBounds(width - 112, 23, 92, 34);
    }
    footer.Invalidate();
  }

  private void SaveTask() {
    try {
      var update = new WidgetTaskUpdate(
        title.Value, notes.Value, status.Value ?? "notStarted",
        int.Parse(priority.Value ?? "0", CultureInfo.InvariantCulture),
        category.Value, project.Value, scheduled.DateValue,
        deadline.DateValue, original.UpdatedAt);
      try {
        repository.UpdateTask(original.Id, update);
      } catch (DependencyReviewRequiredException conflict) {
        var names = String.Join(", ", conflict.Conflicts.Select(item => item.Title));
        var answer = MessageBox.Show(this,
          WidgetLoc.Tr(
            $"This day is before unfinished prerequisite work: {names}. Save anyway?",
            $"所选日期早于尚未完成的前置任务：{names}。仍要保存吗？"),
          WidgetLoc.Tr("Plan before prerequisites?", "早于前置任务计划？"), MessageBoxButtons.YesNo,
          MessageBoxIcon.Warning);
        if (answer != DialogResult.Yes) return;
        repository.UpdateTask(original.Id, update with {
          ReviewedPrerequisiteIds = conflict.Conflicts.Select(item => item.Id).ToArray(),
        });
      }
      DialogResult = DialogResult.OK;
      Close();
    } catch (Exception error) {
      feedback.Text = WidgetLoc.FailureMessage(error, "Could not save the task.", "无法保存任务。");
      feedback.Visible = true;
    }
  }

}
