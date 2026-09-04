import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sophie/events/app_check_for_changes_event.dart';
import 'package:sophie/events/app_data_change_event.dart';
import 'package:sophie/events/app_offline_mode_changed_event.dart';
import 'package:sophie/events/app_sync_event.dart';
import 'package:sophie/events/note_saved_event.dart';
import 'package:sophie/events/note_sync_event.dart';
import 'package:sophie/models/note.dart';
import 'package:sophie/screens/event_manager_screen.dart';
import 'package:sophie/services/app_events.dart';
import 'package:sophie/services/backend.dart';
import 'package:sophie/services/note_events.dart';
import 'package:sophie/screens/add_note_screen.dart';
import 'package:sophie/services/base_event.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/utils/list_utils.dart';
import 'package:sophie/widgets/note_card.dart';
import 'package:sophie/widgets/sync_lottie_indicator.dart';

class NotesScreen extends StatefulWidget {
  final List<Note> notes;
  final bool offlineMode;
  final bool usingCache;
  final bool isActive;

  const NotesScreen({
    super.key,
    required this.notes,
    required this.offlineMode,
    required this.usingCache,
    required this.isActive,
  });

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  static const String archivedTag = 'archived';

  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _scrollController = ScrollController();
  final _noteKeys = <String, GlobalKey>{};
  late final EventSubscription<NoteEvent> _noteEventSub;
  late final AppEventSubscription _appEventSub;

  String? _selectedTag;
  int _pendingSyncs = 0;
  int _syncSuccessVersion = 0;

  // Matches #tag (word chars directly after #, no space — distinguishes from markdown headings)
  final _tagRegex = RegExp(
    r'(?<!\S)#([\p{L}\p{N}_]+)',
    multiLine: true,
    unicode: true,
  );

  List<String> _extractTags(String text) {
    return _tagRegex
        .allMatches(text)
        .map((m) => m.group(1)!.toLowerCase())
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _noteEventSub = NoteEventBus.instance.listen(_handleNoteEvent);
    _appEventSub = AppEventBus.instance.listen((event) async {
      if (event is NoteSyncEvent) {
        await _syncNoteChanges();
      } else if (event is AppCheckForChangesEvent) {
        if (event.type == CheckForChangesType.start) {
          _safeSetState(() => _pendingSyncs++);
        } else if (event.type == CheckForChangesType.result) {
          _safeSetState(() {
            _pendingSyncs--;

            if (event.data != null) {
              ListUtils.syncLists(widget.notes, event.data!.notes);
            }
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _noteEventSub.cancel();
    _appEventSub.cancel();
    super.dispose();
  }

  void _markSyncSuccess() {
    _safeSetState(() => _syncSuccessVersion++);
  }

  Future<void> _syncNoteChanges() async {
    try {
      final events = Storage.noteEvents.getOfflineEvents();
      if (events.isEmpty) return;

      final seenSavedNoteIds = <String>{};

      for (final event in events) {
        if (event is NoteSavedEvent) {
          event.skipConflictCheck = !seenSavedNoteIds.add(event.noteId);
        }

        try {
          await event.sync(widget.notes, _safeSetState);
          await Storage.noteEvents.removeEvent(event.eventId);
        } on UnauthorizedException {
          await Storage.noteEvents.removeEvent(event.eventId);
        } on NotFoundException {
          await Storage.noteEvents.removeEvent(event.eventId);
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
      ).showSnackBar(SnackBar(content: Text('Error syncing note changes: $e')));
    }
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _handleNoteEvent(NoteEvent event) async {
    if (await event.apply(context, widget.notes, _safeSetState)) {
      await AppEventBus.instance.emit(AppDataChangeEvent());
    }

    if (widget.usingCache) {
      await Storage.noteEvents.addOrUpdateEvent(event);
    } else {
      _safeSetState(() => _pendingSyncs++);
      unawaited(_syncEventInBackground(event));
    }
  }

  Future<void> _syncEventInBackground(NoteEvent event) async {
    try {
      if (!widget.offlineMode) {
        await event.sync(widget.notes, _safeSetState);
      }
      await Storage.noteEvents.removeEvent(event.eventId);
      // await Future<void>.delayed(const Duration(seconds: 3));
      _markSyncSuccess();
    } catch (e) {
      await Storage.noteEvents.addOrUpdateEvent(event);
      await _handleSyncError(e);
    } finally {
      _safeSetState(() => _pendingSyncs--);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      drawer: Builder(
        builder: (context) {
          final allTags = <String>{};
          for (final note in widget.notes) {
            allTags.addAll(_extractTags(note.text));
          }
          final sorted = allTags.toList()..sort();
          return Drawer(
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text(
                      'Tags',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (sorted.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text('No tags found.'),
                    )
                  else
                    Expanded(
                      child: ListView(
                        children: [
                          if (_selectedTag != null)
                            ListTile(
                              leading: const Icon(Icons.clear),
                              title: const Text('Clear filter'),
                              onTap: () {
                                setState(() => _selectedTag = null);
                                Navigator.of(context).pop();
                              },
                            ),
                          ...sorted.map(
                            (tag) => ListTile(
                              leading: const Icon(Icons.tag),
                              title: Text(tag),
                              selected: _selectedTag == tag,
                              onTap: () {
                                setState(() => _selectedTag = tag);
                                Navigator.of(context).pop();
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
      appBar: AppBar(
        forceMaterialTransparency: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_selectedTag != null)
              Flexible(
                child: Text(
                  'Sophie Notes  •  #$_selectedTag',
                  overflow: TextOverflow.fade,
                  softWrap: false,
                ),
              )
            else
              const Text('Sophie Notes'),
          ],
        ),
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
                          EventManagerScreen(eventStorage: Storage.noteEvents),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_notes',
        onPressed: () async {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => AddNoteScreen(
                offlineMode: widget.offlineMode,
                lockFailed: widget.usingCache,
              ),
            ),
          );
        },
        tooltip: 'Add note',
        child: const Icon(Icons.add),
      ),
      body: Builder(
        builder: (context) {
          final filtered = _selectedTag == null
              ? widget.notes
                    .where((n) => !_extractTags(n.text).contains(archivedTag))
                    .toList()
              : widget.notes
                    .where((n) => _extractTags(n.text).contains(_selectedTag))
                    .toList();

          return RefreshIndicator(
            onRefresh: () async =>
                await AppEventBus.instance.emit(AppSyncEvent()),
            child: filtered.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.6,
                        child: Center(
                          child: Text(
                            _selectedTag != null
                                ? 'No notes tagged #$_selectedTag.'
                                : 'No notes yet.',
                          ),
                        ),
                      ),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      controller: _scrollController,
                      padding: const EdgeInsets.all(4),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 8,
                        ),
                        child: Column(
                          children: [
                            for (
                              var index = 0;
                              index < filtered.length;
                              index++
                            ) ...[
                              if (index > 0) const SizedBox(height: 8),
                              Builder(
                                builder: (context) {
                                  final note = filtered[index];
                                  return NoteCard(
                                    key: _noteKeys.putIfAbsent(
                                      note.id,
                                      GlobalKey.new,
                                    ),
                                    note: note,
                                    scrollController: _scrollController,
                                    allowOverlay: widget.isActive,
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}
