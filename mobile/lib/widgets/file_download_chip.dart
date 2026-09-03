import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/note_file.dart';
import 'package:sophie/services/backend_note_file.dart';
import 'package:sophie/utils/browser_download_stub.dart'
    if (dart.library.html) 'package:sophie/utils/browser_download_web.dart';

class FileDownloadChip extends StatefulWidget {
  final NoteFile file;

  const FileDownloadChip({super.key, required this.file});

  @override
  State<FileDownloadChip> createState() => _FileDownloadChipState();
}

class _FileDownloadChipState extends State<FileDownloadChip> {
  bool _downloading = false;

  bool get _usesLocalFileSystemDownload =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  ({List<int> bytes, String? contentType}) _decodeDataUrl(String dataUrl) {
    final match = RegExp(
      r'^data:([^,]*?),(.*)$',
      dotAll: true,
    ).firstMatch(dataUrl);
    if (match == null) {
      throw FormatException('Invalid data URL');
    }

    final metadata = match.group(1) ?? '';
    final payload = match.group(2) ?? '';
    final parts = metadata.split(';').where((part) => part.isNotEmpty).toList();

    final isBase64 = parts.contains('base64');
    final contentType = parts.isNotEmpty && parts.first != 'base64'
        ? parts.first
        : 'application/octet-stream';

    final bytes = isBase64
        ? base64.decode(payload)
        : utf8.encode(Uri.decodeComponent(payload));

    return (bytes: bytes, contentType: contentType);
  }

  Future<bool> _ensureStoragePermission() async {
    // On Android 11+ (API 30+), WRITE_EXTERNAL_STORAGE is revoked for the
    // public Downloads folder; MANAGE_EXTERNAL_STORAGE is required instead.
    // permission_handler returns PermissionStatus.granted on platforms/API levels
    // where a given permission doesn't apply, so requesting
    // manageExternalStorage is safe on all versions.
    final statuses = await [
      Permission.storage,
      Permission.manageExternalStorage,
    ].request();

    final granted = statuses.values.any((s) => s.isGranted);
    if (granted) return true;

    final permanentlyDenied = statuses.values.any((s) => s.isPermanentlyDenied);
    if (permanentlyDenied && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Storage permission required'),
          content: const Text(
            'Please grant storage access in Settings to download files.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                openAppSettings();
                Navigator.of(ctx).pop();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
    }
    return false;
  }

  Future<void> _download() async {
    if (_usesLocalFileSystemDownload && !await _ensureStoragePermission()) {
      return;
    }
    if (!mounted) return;

    setState(() => _downloading = true);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Downloading ${widget.file.fileName}…'),
        duration: const Duration(minutes: 10),
      ),
    );
    try {
      if (_usesLocalFileSystemDownload) {
        final path = '/storage/emulated/0/Download/${widget.file.fileName}';

        if (getIt.isRegistered(type: BackendNoteFile)) {
          await getIt<BackendNoteFile>().downloadFileTo(widget.file.id, path);
        } else {
          final sink = File(path).openWrite();
          try {
            await File(widget.file.path!).openRead().pipe(sink);
          } finally {
            await sink.close();
          }
        }

        // Notify MediaStore so the file appears in file explorers immediately.
        await const MethodChannel(
          'sophie/media_scanner',
        ).invokeMethod('scanFile', {'path': path});
      } else {
        List<int> bytes;
        String? contentType;

        if (getIt.isRegistered(type: BackendNoteFile)) {
          (bytes, contentType) = await getIt<BackendNoteFile>()
              .downloadFileBytes(widget.file.id);
        } else {
          final dataUrl = widget.file.path;
          if (dataUrl == null || !dataUrl.startsWith('data:')) {
            throw StateError('Offline web downloads require a data URL');
          }

          final decoded = _decodeDataUrl(dataUrl);
          bytes = decoded.bytes;
          contentType = decoded.contentType;
        }

        saveBytesToBrowserDownload(
          bytes: bytes,
          filename: widget.file.fileName,
          mimeType: contentType,
        );
      }

      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _usesLocalFileSystemDownload
                ? 'Saved: ${widget.file.fileName}'
                : 'Download started: ${widget.file.fileName}',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Download failed: $e'),
          duration: const Duration(seconds: 8),
        ),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.insert_drive_file_outlined,
            size: 14,
            color: theme.colorScheme.onSurface,
          ),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              widget.file.fileName,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurface,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          _downloading
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: theme.colorScheme.onSurface,
                  ),
                )
              : GestureDetector(
                  onTap: _download,
                  child: Icon(
                    Icons.download_outlined,
                    size: 14,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
        ],
      ),
    );
  }
}
