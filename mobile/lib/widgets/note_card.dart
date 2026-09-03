import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/note.dart';
import 'package:sophie/models/note_collaborator.dart';
import 'package:sophie/screens/add_note_screen.dart';
import 'package:sophie/services/backend_note.dart';
import 'package:sophie/widgets/collapsible_body.dart';
import 'package:sophie/widgets/markdown_pager.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:sophie/widgets/file_download_chip.dart';
import 'package:sophie/widgets/note_chip.dart';

class NoteCard extends StatefulWidget {
  final Note note;
  final ScrollController scrollController;
  final bool allowOverlay;

  const NoteCard({
    super.key,
    required this.note,
    required this.scrollController,
    required this.allowOverlay,
  });

  @override
  State<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends State<NoteCard> {
  final _cardKey = GlobalKey();
  final _overlayController = OverlayPortalController();
  double _overlayTop = 0;
  double _overlayLeft = 0;
  bool _acquiringLock = false;
  bool _collapsed = true;
  bool _overflows = false;
  final Set<String> _checkedItems = {};

  static const double _minContentHeight = 60;
  static const double _maxCollapsedHeight = 300;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
    widget.scrollController.position.isScrollingNotifier.addListener(
      positionNotifierListener,
    );
  }

  @override
  void didUpdateWidget(covariant NoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.note.id != widget.note.id) {
      if (_overlayController.isShowing) {
        _overlayController.hide();
      }
    }

    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      oldWidget.scrollController.position.isScrollingNotifier.removeListener(
        positionNotifierListener,
      );
      widget.scrollController.addListener(_onScroll);
      widget.scrollController.position.isScrollingNotifier.addListener(
        positionNotifierListener,
      );
    }

    if (oldWidget.allowOverlay != widget.allowOverlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
    }
  }

  void positionNotifierListener() {
    if (!widget.scrollController.position.isScrollingNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    widget.scrollController.position.isScrollingNotifier.removeListener(
      positionNotifierListener,
    );
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !widget.allowOverlay) {
      if (_overlayController.isShowing) _overlayController.hide();
      return;
    }

    final canEdit =
        widget.note.isOwner || widget.note.right == CollaboratorRight.edit;
    if (!canEdit) return;

    final renderBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) return;

    final size = renderBox.size;
    final topLeft = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final cardTop = topLeft.dy;
    final cardBottom = cardTop + size.height;

    final mq = MediaQuery.of(context);
    final viewTop = mq.padding.top + kToolbarHeight;

    // Float when the edit button itself (16px padding + ~40px compact button = 56px
    // from card top) has scrolled behind the AppBar, but the card is still visible.
    final shouldFloat =
        cardTop < 30 && cardBottom > viewTop + kToolbarHeight + 40;

    // debugPrint(
    //   '[NoteCard] cardTop=$cardTop cardBottom=$cardBottom '
    //   'viewTop=$viewTop buttonBottom=${cardTop + 56} '
    //   'shouldFloat=$shouldFloat isShowing=${_overlayController.isShowing}',
    // );

    if (shouldFloat && !_overlayController.isShowing) {
      const horizontalInset = 16.0;
      const editButtonWidth = 40.0;
      _overlayTop = viewTop + 4;
      _overlayLeft =
          (topLeft.dx + size.width - horizontalInset - editButtonWidth).clamp(
            0.0,
            overlayBox.size.width - editButtonWidth,
          ) +
          5;
      _overlayController.show();
    } else if (!shouldFloat && _overlayController.isShowing) {
      _overlayController.hide();
    }
  }

  Future<void> _openEdit(BuildContext ctx) async {
    if (_acquiringLock) return;
    setState(() => _acquiringLock = true);

    String latestText = widget.note.text;
    bool lockFailed = false;
    try {
      if (getIt.isRegistered(type: BackendNote)) {
        final result = await getIt<BackendNote>().acquireNoteLock(
          widget.note.id,
        );
        latestText = result.text;
      }
    } on NoteLockedException {
      if (!ctx.mounted) return;
      setState(() => _acquiringLock = false);
      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(
          content: Text(
            'Someone else is editing this note. Please try again later.',
          ),
        ),
      );

      return;
    } catch (_) {
      // Network error: open in offline mode so the user can still edit.
      lockFailed = true;
    }

    if (!ctx.mounted) return;
    widget.note.text = widget.note.todoList && _checkedItems.isNotEmpty
        ? _removeCheckedItems(latestText)
        : latestText;

    setState(() {
      _acquiringLock = false;
      widget.note.hasConflict =
          false; // clear conflict flag when opening editor
    });

    final result = await Navigator.of(ctx).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddNoteScreen(
          existingNote: widget.note,
          lockFailed: lockFailed,
          offlineMode: !getIt.isRegistered(type: BackendNote),
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() => _checkedItems.clear());

      await Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 400),
        alignment: 0.2,
      );
    } else if (mounted) {
      setState(() {
        widget.note.text = latestText;
      });
    }
  }

  Widget _editButton(BuildContext ctx) {
    final editControl = _acquiringLock
        ? const SizedBox(
            width: 40,
            height: 40,
            child: Padding(
              padding: EdgeInsets.all(8),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit note',
            visualDensity: VisualDensity.compact,
            onPressed: () => _openEdit(ctx),
          );

    if (!widget.note.hasConflict) return editControl;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Conflict detected',
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.error,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.priority_high_rounded,
              size: 12,
              color: Theme.of(ctx).colorScheme.onError,
            ),
          ),
        ),
        const SizedBox(width: 4),
        editControl,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final updatedAt = _formatDate(widget.note.updatedAt);

    final canEdit =
        widget.note.isOwner || widget.note.right == CollaboratorRight.edit;

    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: (ctx) => Positioned(
        top: _overlayTop,
        left: _overlayLeft,
        child: Material(color: Colors.transparent, child: _editButton(ctx)),
      ),
      child: Card(
        key: _cardKey,
        color: widget.note.color != null
            ? Color(
                int.parse('FF${widget.note.color!.substring(1)}', radix: 16),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: _minContentHeight,
                    ),
                    child: _buildNoteBody(),
                  ),
                  if (canEdit)
                    Positioned(top: -8, right: -8, child: _editButton(context)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.note.isOwner)
                        NoteChip(
                          icon: Icons.edit,
                          label: 'Owner',
                          color: theme.colorScheme.primaryContainer,
                          textColor: theme.colorScheme.onPrimaryContainer,
                        )
                      else
                        NoteChip(
                          icon: widget.note.right == CollaboratorRight.edit
                              ? Icons.edit
                              : Icons.visibility,
                          label: widget.note.right == CollaboratorRight.edit
                              ? 'Can edit'
                              : 'View only',
                          color: theme.colorScheme.secondaryContainer,
                          textColor: theme.colorScheme.onSecondaryContainer,
                        ),
                      ...widget.note.collaborators.map(
                        (c) => NoteChip(
                          icon: Icons.person,
                          label: c.name,
                          color: theme.colorScheme.tertiaryContainer,
                          textColor: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    updatedAt,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (widget.note.files.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: widget.note.files
                      .map((f) => FileDownloadChip(file: f))
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  MarkdownStyleSheet get _headingStyleSheet {
    final theme = Theme.of(context);
    return MarkdownStyleSheet.fromTheme(theme).copyWith(
      h1: theme.textTheme.headlineSmall?.copyWith(fontSize: 26),
      h2: theme.textTheme.titleLarge?.copyWith(fontSize: 20),
      h1Padding: const EdgeInsets.only(top: 0, bottom: 4),
      h2Padding: const EdgeInsets.only(top: 8, bottom: 8),
      h3Padding: const EdgeInsets.only(top: 8, bottom: 8),
      h4Padding: const EdgeInsets.only(top: 8, bottom: 8),
      h5Padding: const EdgeInsets.only(top: 8, bottom: 8),
      h6Padding: const EdgeInsets.only(top: 8, bottom: 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(bottom: BorderSide(width: 1, color: theme.dividerColor)),
      ),
    );
  }

  Widget _buildNoteBody() {
    final pages = widget.note.text
        .split(RegExp(r'\n\s*---\s*\n'))
        .reversed
        .where((p) => p.trim().isNotEmpty)
        .toList();

    if (pages.length > 1) {
      final lines = pages.last.split('\n');
      final hasPinnedHeader =
          lines.isNotEmpty && RegExp(r'^\s*#\s+\S').hasMatch(lines.first);
      final pinnedHeader = hasPinnedHeader ? lines.first.trimRight() : null;
      if (hasPinnedHeader) {
        pages[pages.length - 1] = lines.skip(1).join('\n');
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pinnedHeader != null) _buildTextSegment(pinnedHeader),
          MarkdownPager(
            key: ValueKey(widget.note.text),
            pages: pages,
            minContentHeight: _minContentHeight,
            pageBuilder: (pageText) {
              return _buildNoteContent(pageText);
            },
          ),
        ],
      );
    }

    return _buildNoteContent(widget.note.text);
  }

  Widget _buildNoteContent(String text) {
    final content = widget.note.todoList
        ? _buildTodoListBody(text)
        : _buildTextSegment(text);

    if (widget.note.dontFold) {
      return content;
    }

    return _buildCollapsibleBody(content);
  }

  Widget _buildCollapsibleBody(Widget content) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CollapsibleBody(
          maxHeight: _maxCollapsedHeight,
          collapsed: _collapsed,
          onOverflowDetected: (overflows) {
            if (overflows != _overflows && mounted) {
              setState(() => _overflows = overflows);
            }
          },
          child: content,
        ),
        if (_overflows)
          GestureDetector(
            onTap: () => setState(() => _collapsed = !_collapsed),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _collapsed ? 'Show more' : 'Show less',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 13,
                    ),
                  ),
                  Icon(
                    _collapsed
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_up,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    return '${dt.year}-${_pad(dt.month)}-${_pad(dt.day)}';
  }

  // Replaces runs of extra blank lines with non-breaking space paragraphs so
  // the user's intentional vertical spacing is preserved when rendered as Markdown.
  String _preserveBlankLines(String text) {
    return text.replaceAllMapped(RegExp(r'\n{2,}'), (match) {
      final extraBlanks = match[0]!.length - 1;
      final spacers = List.filled(extraBlanks, '\u00A0').join('\n\n');
      return '\n\n$spacers\n\n';
    });
  }

  String _pad(int n) => n.toString().padLeft(2, '0');

  /// Returns [text] with any list items whose text appears in [_checkedItems]
  /// removed. Used to strip ticked-off todo items before opening the editor.
  String _removeCheckedItems(String text) {
    final lines = text.split('\n');
    final filtered = lines.where((line) {
      final match = _listRegex.firstMatch(line);
      return match == null || !_checkedItems.contains(match.group(1));
    });
    return filtered.join('\n');
  }

  Widget _buildTodoListBody(String text) {
    final theme = Theme.of(context);
    final segments = _parseTodoList(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: segments.map((segment) {
        if (segment is _ListItemSegment) {
          final checked = _checkedItems.contains(segment.text);
          return InkWell(
            onTap: () => setState(() {
              if (checked) {
                _checkedItems.remove(segment.text);
              } else {
                _checkedItems.add(segment.text);
              }
            }),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      checked ? Icons.check_box : Icons.check_box_outline_blank,
                      size: 18,
                      color: checked
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      segment.text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: checked
                            ? theme.colorScheme.onSurfaceVariant.withAlpha(128)
                            : null,
                        decoration: checked ? TextDecoration.lineThrough : null,
                        decorationColor: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else if (segment is _SpacerSegment) {
          return const SizedBox(height: 12);
        } else {
          final textSeg = segment as _TextSegment;
          return _buildTextSegment(textSeg.text);
        }
      }).toList(),
    );
  }

  static final _listRegex = RegExp(r'^-\s+(.+)\s*$');

  // Matches Hungarian phone numbers: +36, 0036, or 06 followed by 9 digits,
  // with optional spaces, dashes, or slashes between digit groups.
  static final _huPhoneRegex = RegExp(
    r'(\+36|0036|06)((?:[ /\-]?\d){9})(?!\w)',
  );

  // Matches email addresses
  static final _emailRegex = RegExp(r'[\w\.\-+]+@[\w\.\-]+\.\w{2,}');

  String _linkifyPhoneNumbers(String text) {
    return text.replaceAllMapped(_huPhoneRegex, (match) {
      final raw = match[0]!;
      final digits = match[2]!.replaceAll(RegExp(r'[ /\-]'), '');
      return '[$raw](tel:+36$digits)';
    });
  }

  String _linkifyEmails(String text) {
    return text.replaceAllMapped(_emailRegex, (match) {
      final email = match[0]!;
      return '[$email](mailto:$email)';
    });
  }

  Widget _buildTextSegment(String text) {
    text = _preserveBlankLines(text);
    text = _linkifyPhoneNumbers(text);
    text = _linkifyEmails(text);

    return SelectionArea(
      child: MarkdownBody(
        data: text,
        softLineBreak: true,
        styleSheet: _headingStyleSheet,
        onTapLink: (_, href, _) {
          if (href != null) {
            launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
          }
        },
      ),
    );
  }

  static List<_TodoSegment> _parseTodoList(String text) {
    final lines = text.split('\n');
    final segments = <_TodoSegment>[];
    final buffer = StringBuffer();

    void flushBuffer() {
      if (buffer.isEmpty) return;
      final rawBuffer = buffer.toString();
      final buffered = rawBuffer.trimRight();
      if (buffered.isNotEmpty) {
        segments.add(_TextSegment(buffered));
        final trailingLineBreaks =
            RegExp(r'\n+$').firstMatch(rawBuffer)?.group(0)?.length ?? 0;
        for (var index = 1; index < trailingLineBreaks; index++) {
          segments.add(_SpacerSegment());
        }
      } else {
        final lineCount = rawBuffer.split('\n').length - 1;
        for (var i = 0; i < lineCount; i++) {
          segments.add(_SpacerSegment());
        }
      }
      buffer.clear();
    }

    for (final line in lines) {
      final match = _listRegex.firstMatch(line);
      if (match != null) {
        flushBuffer();
        segments.add(_ListItemSegment(match.group(1)!));
      } else {
        buffer.writeln(line);
      }
    }

    flushBuffer();

    return segments;
  }
}

sealed class _TodoSegment {}

class _TextSegment extends _TodoSegment {
  final String text;
  _TextSegment(this.text);
}

class _ListItemSegment extends _TodoSegment {
  final String text;
  _ListItemSegment(this.text);
}

class _SpacerSegment extends _TodoSegment {}
