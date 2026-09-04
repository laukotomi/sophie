import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:sophie/events/app_check_for_changes_event.dart';
import 'package:sophie/events/app_data_change_event.dart';
import 'package:sophie/events/app_offline_mode_changed_event.dart';
import 'package:sophie/events/app_sync_event.dart';
import 'package:sophie/events/task_sync_event.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/app_events.dart';
import 'package:sophie/screens/add_task_screen.dart';
import 'package:sophie/screens/alert_manager_screen.dart';
import 'package:sophie/screens/event_manager_screen.dart';
import 'package:sophie/services/backend.dart';
import 'package:sophie/services/base_event.dart';
import 'package:sophie/services/notification_events.dart';
import 'package:sophie/services/single_flight.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';
import 'package:sophie/utils/list_utils.dart';
import 'package:sophie/widgets/sync_lottie_indicator.dart';
import 'package:sophie/widgets/task_card.dart';
import 'package:table_calendar/table_calendar.dart';

class TasksScreen extends StatefulWidget {
  final List<Task> tasks;
  final bool offlineMode;
  final bool usingCache;

  const TasksScreen({
    super.key,
    required this.tasks,
    required this.offlineMode,
    required this.usingCache,
  });

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  late final EventSubscription<TaskEvent> _taskEventSub;
  late final AppEventSubscription _appEventSub;

  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  int _pendingSyncs = 0;
  int _syncSuccessVersion = 0;
  final _taskEventDrain = SingleFlight();

  @override
  void initState() {
    super.initState();
    _taskEventSub = TaskEventBus.instance.listen(_handleTaskEvent);
    if (!kIsWeb) {
      NotificationEventBus.instance.register(_syncTaskChanges);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncTaskChanges());
    }
    _appEventSub = AppEventBus.instance.listen(_handleAppEvents);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _taskEventSub.cancel();
    _appEventSub.cancel();
    if (!kIsWeb) {
      NotificationEventBus.instance.unregister();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncTaskChanges();
    }
  }

  Future<void> _handleAppEvents(AppEvent event) async {
    if (event is TaskSyncEvent) {
      await _syncTaskChanges();
    } else if (event is AppCheckForChangesEvent) {
      if (event.type == CheckForChangesType.start) {
        _safeSetState(() => _pendingSyncs++);
      } else if (event.type == CheckForChangesType.result) {
        bool hasChanges = false;
        final added = <Task>[];
        final updated = <Task>[];
        final removed = <Task>[];

        _safeSetState(() {
          _pendingSyncs--;

          if (event.data != null) {
            hasChanges = ListUtils.syncLists(
              widget.tasks,
              event.data!.tasks,
              onAdd: added.add,
              onUpdate: (_, newTask) => updated.add(newTask),
              onRemove: removed.add,
            );
          }
        });

        if (hasChanges) {
          for (final task in removed) {
            await AlertNotifications.cancelForTask(task.id);
          }

          for (final task in [...added, ...updated]) {
            await AlertNotifications.scheduleAlertsForTask(task);
          }

          await _pushTasksToWidget();
        }
      }
    }
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void _markSyncSuccess() => _safeSetState(() => _syncSuccessVersion++);

  Future<void> _syncTaskChanges() {
    return _taskEventDrain.run(_drainTaskEvents);
  }

  Future<void> _drainTaskEvents() async {
    try {
      final events = Storage.taskEvents.getOfflineEvents();
      if (events.isEmpty) return;

      for (final event in events) {
        try {
          await event.apply(context, widget.tasks, _safeSetState);
          await event.sync(widget.tasks, _safeSetState);
          await Storage.taskEvents.removeEvent(event.eventId);
        } on UnauthorizedException {
          await Storage.taskEvents.removeEvent(event.eventId);
        } on NotFoundException {
          await Storage.taskEvents.removeEvent(event.eventId);
        }
      }
    } catch (e) {
      await _handleSyncError(e);
      rethrow;
    }
  }

  Future<void> _handleSyncError(Object e) async {
    await AppEventBus.instance.emit(
      AppOfflineModeChangedEvent(offlineMode: true),
    );

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error syncing task changes: $e')));
    }
  }

  Future<void> _handleTaskEvent(TaskEvent event) async {
    if (await event.apply(context, widget.tasks, _safeSetState)) {
      await AppEventBus.instance.emit(AppDataChangeEvent());
    }

    if (widget.usingCache) {
      await Storage.taskEvents.addOrUpdateEvent(event);
    } else {
      _safeSetState(() => _pendingSyncs++);
      unawaited(_syncEventInBackground(event));
    }

    await _pushTasksToWidget();
  }

  Future<void> _syncEventInBackground(TaskEvent event) async {
    try {
      if (!widget.offlineMode) {
        await event.sync(widget.tasks, _safeSetState);
      }
      await Storage.taskEvents.removeEvent(event.eventId);
      _markSyncSuccess();
    } on NotFoundException {
      await Storage.taskEvents.removeEvent(event.eventId);
      _markSyncSuccess();
    } catch (e) {
      await Storage.taskEvents.addOrUpdateEvent(event);
      await _handleSyncError(e);
    } finally {
      _safeSetState(() => _pendingSyncs--);
    }
  }

  Set<DateTime> get _daysWithTasks => widget.tasks
      .where((t) => t.dueAt != null)
      .map((t) => DateTime(t.dueAt!.year, t.dueAt!.month, t.dueAt!.day))
      .toSet();

  List<Task> get _filteredTasks {
    if (_selectedDay == null) return widget.tasks;
    return widget.tasks
        .where((t) => t.dueAt != null && isSameDay(t.dueAt!, _selectedDay!))
        .toList();
  }

  Future<void> _pushTasksToWidget() async {
    if (!Platform.isAndroid) return;

    final pending = widget.tasks.where((t) => t.doneAt == null).toList();
    final json = jsonEncode(
      pending
          .map(
            (t) => {
              'id': t.id,
              'text': t.text,
              'dueAt': t.dueAt?.toIso8601String(),
              'color': t.color,
            },
          )
          .toList(),
    );
    await HomeWidget.saveWidgetData<String>('tasks_json', json);
    await HomeWidget.updateWidget(
      qualifiedAndroidName: 'com.example.sophie.TasksWidgetReceiver',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final daysWithTasks = _daysWithTasks;
    final filteredTasks = _filteredTasks;
    return Scaffold(
      key: _scaffoldKey,
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Calendar',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TableCalendar(
                firstDay: DateTime.utc(2000, 1, 1),
                lastDay: DateTime.utc(2100, 12, 31),
                focusedDay: _focusedDay,
                calendarFormat: CalendarFormat.month,
                availableCalendarFormats: const {CalendarFormat.month: 'Month'},
                selectedDayPredicate: (day) =>
                    _selectedDay != null && isSameDay(day, _selectedDay!),
                onDaySelected: (selectedDay, focusedDay) {
                  setState(() {
                    _selectedDay =
                        isSameDay(selectedDay, _selectedDay ?? DateTime(0))
                        ? null
                        : selectedDay;
                    _focusedDay = focusedDay;
                  });
                  Navigator.of(context).pop();
                },
                onPageChanged: (focusedDay) {
                  setState(() => _focusedDay = focusedDay);
                },
                eventLoader: (day) {
                  final normalized = DateTime(day.year, day.month, day.day);
                  return daysWithTasks.contains(normalized) ? [true] : [];
                },
                calendarStyle: CalendarStyle(
                  markerDecoration: BoxDecoration(
                    color: colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              if (_selectedDay != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.clear),
                      label: const Text('Clear filter'),
                      onPressed: () {
                        setState(() => _selectedDay = null);
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      appBar: AppBar(
        forceMaterialTransparency: true,
        leading: IconButton(
          icon: const Icon(Icons.calendar_month_outlined),
          tooltip: 'Calendar',
          onPressed: () => _scaffoldKey.currentState!.openDrawer(),
        ),
        title: _selectedDay != null
            ? Text('Tasks  •  ${DateFormat('MMM d').format(_selectedDay!)}')
            : const Text('Sophie Tasks'),
        actions: [
          SyncLottieIndicator(
            pendingSyncs: _pendingSyncs,
            successVersion: _syncSuccessVersion,
          ),
          if (widget.usingCache)
            Tooltip(
              message: 'Showing cached data — could not reach server',
              child: IconButton(
                icon: const Icon(Icons.cloud_off, color: Colors.orange),
                onPressed: () async {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          EventManagerScreen(eventStorage: Storage.taskEvents),
                    ),
                  );
                },
              ),
            ),
          IconButton(
            icon: Icon(Icons.notifications_outlined),
            tooltip: 'Alert settings',
            onPressed: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const AlertManagerScreen()),
              );
              setState(() {});
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_tasks',
        onPressed: () async {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => AddTaskScreen(offlineMode: widget.usingCache),
            ),
          );
        },
        tooltip: 'Add task',
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await AppEventBus.instance.emit(AppSyncEvent());
        },
        child: filteredTasks.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.6,
                    child: Center(
                      child: Text(
                        _selectedDay != null
                            ? 'No tasks on ${DateFormat('MMM d').format(_selectedDay!)}.'
                            : 'No tasks yet.',
                      ),
                    ),
                  ),
                ],
              )
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(4),
                itemCount: filteredTasks.length,
                itemBuilder: (context, i) {
                  final task = filteredTasks[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TaskCard(task: task, offlineMode: widget.usingCache),
                  );
                },
              ),
      ),
    );
  }
}
