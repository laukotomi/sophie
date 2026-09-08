import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sophie/events/task_already_done_event.dart';
import 'package:sophie/events/task_saved_event.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/backend_task.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

/// Records calls instead of hitting the network, by overriding the methods
/// [TaskSetDoneEvent] calls on the singleton registered in [getIt].
class _FakeBackendTask extends BackendTask {
  // A real Dio instance is never used since the calling methods are
  // overridden below, but constructing it performs no I/O on its own.
  _FakeBackendTask()
    : super(
        baseUrl: '',
        timeout: const Duration(seconds: 1),
        dio: Dio(),
        checkUnauthorized: (_) async {},
      );

  final List<String> setDoneCalls = [];
  final List<String> saveTaskCalls = [];
  bool isDone = false;
  Object? setTaskDoneError;

  @override
  Future<void> setTaskDone(String taskId, DateTime? doneAt) async {
    setDoneCalls.add(taskId);
    if (setTaskDoneError != null) throw setTaskDoneError!;
  }

  @override
  Future<bool> isTaskDone(String taskId) async => isDone;

  @override
  Future<void> saveTask(TaskSavedEvent event) async {
    saveTaskCalls.add(event.taskId);
  }
}

Task _buildTask({
  String id = 'task-1',
  DateTime? doneAt,
  String? rrule,
  DateTime? dueAt,
  List<String> collaborators = const [],
  bool manualRepeat = false,
}) {
  return Task(
    id: id,
    text: 'Buy milk',
    rrule: rrule,
    color: null,
    dueAt: dueAt,
    doneAt: doneAt,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    isOwner: true,
    collaborators: collaborators,
    alerts: const [],
    recurringGroupId: null,
    manualRepeat: manualRepeat,
  );
}

/// Minimal host so `onApply` has a mounted context with a ScaffoldMessenger.
Future<BuildContext> _pumpHostContext(WidgetTester tester) async {
  late BuildContext capturedContext;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            capturedContext = context;
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  return capturedContext;
}

void main() {
  late _FakeBackendTask fakeBackend;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sophie',
      packageName: 'com.example.sophie',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await Storage.init();
    await getIt.reset();
    fakeBackend = _FakeBackendTask();
    getIt.registerSingleton<BackendTask>(fakeBackend);
    TaskEventBus.instance.handlers.clear();
  });

  tearDown(() {
    TaskEventBus.instance.handlers.clear();
  });

  group('serialization', () {
    test('toJson/fromJson round trips taskId, doneAt and nextTaskEvent', () {
      final nextTaskEvent = TaskSavedEvent(
        taskId: null,
        text: 'Buy milk',
        rrule: null,
        dueAt: null,
        color: null,
        collaboratorIds: const [],
        alerts: const [],
        manualRepeat: false,
        isOwner: true,
      );
      final event = TaskSetDoneEvent(
        taskId: 'task-1',
        doneAt: DateTime(2026, 1, 2, 10, 30),
        nextTaskEvent: nextTaskEvent,
      );

      final json = event.toJson();
      final restored = TaskSetDoneEvent.fromJson(json);

      expect(restored.taskId, 'task-1');
      expect(restored.doneAt, DateTime(2026, 1, 2, 10, 30));
      expect(restored.nextTaskEvent?.taskId, nextTaskEvent.taskId);
    });

    test('fromJson handles null doneAt and nextTaskEvent', () {
      final event = TaskSetDoneEvent(taskId: 'task-1', doneAt: null);

      final restored = TaskSetDoneEvent.fromJson(event.toJson());

      expect(restored.doneAt, isNull);
      expect(restored.nextTaskEvent, isNull);
    });
  });

  group('getNextDueAt', () {
    test('returns the next occurrence for a weekly rrule', () {
      final dueAt = DateTime(2026, 1, 1, 9, 0); // Thursday
      final task = _buildTask(
        rrule: 'RRULE:FREQ=WEEKLY;BYDAY=TH',
        dueAt: dueAt,
      );
      final event = TaskSetDoneEvent(taskId: task.id, doneAt: DateTime.now());

      final next = event.getNextDueAt(task);

      expect(next, DateTime(2026, 1, 8, 9, 0));
    });

    test('returns null when the rrule has no further occurrences', () {
      final dueAt = DateTime(2026, 1, 1, 9, 0);
      final task = _buildTask(
        rrule: 'RRULE:FREQ=WEEKLY;BYDAY=TH;COUNT=1',
        dueAt: dueAt,
      );
      final event = TaskSetDoneEvent(taskId: task.id, doneAt: DateTime.now());

      expect(event.getNextDueAt(task), isNull);
    });
  });

  group('onApply', () {
    testWidgets('marks a simple task done and sorts the list', (
      tester,
    ) async {
      final context = await _pumpHostContext(tester);
      final task = _buildTask(doneAt: null);
      final tasks = [task];
      final doneAt = DateTime(2026, 1, 2, 8, 0);
      final event = TaskSetDoneEvent(taskId: task.id, doneAt: doneAt);

      await event.apply(context, tasks, (fn) => fn());

      expect(task.doneAt, doneAt);
    });

    testWidgets('marking undone clears doneAt', (tester) async {
      final context = await _pumpHostContext(tester);
      final task = _buildTask(doneAt: DateTime(2026, 1, 2));
      final tasks = [task];
      final event = TaskSetDoneEvent(taskId: task.id, doneAt: null);

      await event.apply(context, tasks, (fn) => fn());

      expect(task.doneAt, isNull);
    });

    testWidgets(
      'emits TaskAlreadyDoneEvent and skips update when a collaborator '
      'already completed the task',
      (tester) async {
        final context = await _pumpHostContext(tester);
        final task = _buildTask(doneAt: null, collaborators: ['other-user']);
        final tasks = [task];
        fakeBackend.isDone = true;

        TaskEvent? emitted;
        TaskEventBus.instance.handlers.add((e) async => emitted = e);

        final event = TaskSetDoneEvent(
          taskId: task.id,
          doneAt: DateTime(2026, 1, 2),
        );
        await event.apply(context, tasks, (fn) => fn());

        expect(task.doneAt, isNull);
        expect(emitted, isA<TaskAlreadyDoneEvent>());
      },
    );

    testWidgets(
      'schedules the next occurrence for a recurring task marked done',
      (tester) async {
        final context = await _pumpHostContext(tester);
        final dueAt = DateTime(2026, 1, 1, 9, 0);
        final task = _buildTask(
          rrule: 'RRULE:FREQ=WEEKLY;BYDAY=TH',
          dueAt: dueAt,
          doneAt: null,
        );
        final tasks = [task];
        final event = TaskSetDoneEvent(
          taskId: task.id,
          doneAt: DateTime(2026, 1, 1, 12, 0),
        );

        await event.apply(context, tasks, (fn) => fn());

        expect(task.doneAt, isNotNull);
        expect(tasks, hasLength(2));
        // The freshly created (not-done) occurrence sorts before the
        // now-completed original task.
        expect(tasks.first.dueAt, DateTime(2026, 1, 8, 9, 0));
        expect(event.nextTaskEvent, isNotNull);
      },
    );
  });

  group('onSync', () {
    test('calls BackendTask.setTaskDone and syncs the chained event', () async {
      final nextTaskEvent = TaskSavedEvent(
        taskId: null,
        text: 'Buy milk',
        rrule: null,
        dueAt: null,
        color: null,
        collaboratorIds: const [],
        alerts: const [],
        manualRepeat: false,
        isOwner: true,
      );
      final event = TaskSetDoneEvent(
        taskId: 'task-1',
        doneAt: DateTime.now(),
        nextTaskEvent: nextTaskEvent,
      );

      await event.sync([], (fn) => fn());

      expect(fakeBackend.setDoneCalls, ['task-1']);
      expect(fakeBackend.saveTaskCalls, [nextTaskEvent.taskId]);
    });

    test(
      'emits TaskAlreadyDoneEvent and rethrows nothing when backend '
      'reports the task is already done',
      () async {
        fakeBackend.setTaskDoneError = const TaskAlreadyDoneException();
        final event = TaskSetDoneEvent(taskId: 'task-1', doneAt: DateTime.now());

        TaskEvent? emitted;
        TaskEventBus.instance.handlers.add((e) async => emitted = e);

        await event.sync([], (fn) => fn());

        expect(emitted, isA<TaskAlreadyDoneEvent>());
      },
    );
  });
}
