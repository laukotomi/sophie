import 'package:flutter/material.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/screens/add_task_screen.dart';
import 'package:sophie/services/task_events.dart';
import 'package:sophie/utils/note_colors.dart';
import 'package:sophie/widgets/note_chip.dart';

class TaskCard extends StatefulWidget {
  final Task task;
  final bool offlineMode;

  const TaskCard({super.key, required this.task, this.offlineMode = false});

  @override
  State<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<TaskCard> {
  bool _loading = false;

  Future<void> _toggleDone() async {
    setState(() => _loading = true);
    final markingDone = widget.task.doneAt == null;
    try {
      await TaskEventBus.instance.emit(
        TaskSetDoneEvent(
          taskId: widget.task.id,
          doneAt: markingDone ? DateTime.now() : null,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openEdit() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddTaskScreen(
          existingTask: widget.task,
          offlineMode: widget.offlineMode,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = widget.task.doneAt != null;

    return Card(
      color: widget.task.color != null ? hexToColor(widget.task.color!) : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _loading
                    ? Padding(
                        padding: const EdgeInsets.all(10.0),
                        child: const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        onPressed: _toggleDone,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          done
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: done ? theme.colorScheme.primary : null,
                        ),
                      ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.task.text,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done
                          ? theme.colorScheme.onSurface.withAlpha(120)
                          : null,
                    ),
                  ),
                ),
                if (widget.task.isOwner)
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Edit task',
                    visualDensity: VisualDensity.compact,
                    onPressed: _openEdit,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.task.isOwner)
                        NoteChip(
                          icon: Icons.check_circle_outline,
                          //label: 'Owner',
                          color: theme.colorScheme.primaryContainer,
                          textColor: theme.colorScheme.onPrimaryContainer,
                        )
                      else
                        NoteChip(
                          icon: Icons.person_outline,
                          //label: 'Collaborator',
                          color: theme.colorScheme.secondaryContainer,
                          textColor: theme.colorScheme.onSecondaryContainer,
                        ),
                      ...widget.task.collaborators.map(
                        (c) => NoteChip(
                          icon: Icons.person,
                          //label: c.name,
                          color: theme.colorScheme.tertiaryContainer,
                          textColor: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                      if (widget.task.rrule != null &&
                          widget.task.rrule!.isNotEmpty)
                        NoteChip(
                          icon: Icons.repeat,
                          //label: 'Recurring',
                          color: theme.colorScheme.secondaryContainer,
                          textColor: theme.colorScheme.onSecondaryContainer,
                        ),
                      if (widget.task.alerts.isNotEmpty)
                        NoteChip(
                          icon: Icons.notifications_outlined,
                          label: '${widget.task.alerts.length}',
                          color: theme.colorScheme.secondaryContainer,
                          textColor: theme.colorScheme.onSecondaryContainer,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (widget.task.dueAt != null)
                      Tooltip(
                        message: 'Due time',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule,
                              size: 14,
                              color: _isDueOverdue()
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatDue(),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _isDueOverdue()
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (done)
                      Tooltip(
                        message: 'Completed',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatDone(),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDue() {
    if (widget.task.dueAt == null) return '';
    final d = widget.task.dueAt!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(d.year, d.month, d.day);
    final diffDays = dueDay.difference(today).inDays;
    final time = '${_pad(d.hour)}:${_pad(d.minute)}';

    if (diffDays == 0) return time;
    if (diffDays == 1) return 'Tomorrow $time';
    if (diffDays > 1 && diffDays < 7) {
      const weekdays = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      return '${weekdays[d.weekday - 1]} $time';
    }

    return '${d.year}-${_pad(d.month)}-${_pad(d.day)} $time';
  }

  String _formatDone() {
    final doneAt = widget.task.doneAt!;
    final now = DateTime.now();
    final completedToday =
        doneAt.year == now.year &&
        doneAt.month == now.month &&
        doneAt.day == now.day;
    final time = '${_pad(doneAt.hour)}:${_pad(doneAt.minute)}';

    if (completedToday) return time;
    return '${doneAt.year}-${_pad(doneAt.month)}-${_pad(doneAt.day)} $time';
  }

  bool _isDueOverdue() {
    if (widget.task.dueAt == null || widget.task.doneAt != null) return false;
    return widget.task.dueAt!.isBefore(DateTime.now());
  }

  String _pad(int n) => n.toString().padLeft(2, '0');
}
