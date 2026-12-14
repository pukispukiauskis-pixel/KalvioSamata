import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

Future<void> showUpdateDialog(
  BuildContext context,
  UpdateInfo updateInfo,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => UpdateDialog(updateInfo: updateInfo),
  );
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({
    super.key,
    required this.updateInfo,
  });

  final UpdateInfo updateInfo;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _isDownloading = false;
  double? _progress;
  int _receivedBytes = 0;
  int _totalBytes = -1;
  String? _downloadedFilePath;
  String? _statusMessage;
  String? _errorMessage;

  Future<void> _startUpdate() async {
    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _receivedBytes = 0;
      _totalBytes = -1;
      _errorMessage = null;
      _statusMessage = 'Siunčiamas atnaujinimas...';
    });

    try {
      final file = await AppUpdateService.downloadApk(
        updateInfo: widget.updateInfo,
        onProgress: (progress, received, total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _progress = progress;
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _isDownloading = false;
        _progress = 1.0;
        _downloadedFilePath = file.path;
        _statusMessage = 'Atsisiųsta! Paleidžiamas Android diegimas...';
      });

      await _launchInstaller(file.path);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isDownloading = false;
        _errorMessage = 'Nepavyko atsisiųsti atnaujinimo: $error';
      });
    }
  }

  Future<void> _launchInstaller(String filePath) async {
    final result = await AppUpdateService.installApk(filePath);
    if (!mounted) {
      return;
    }

    if (result.type == ResultType.done) {
      setState(() {
        _errorMessage = null;
        _statusMessage =
            'Diegimo langas atidarytas. Patvirtinkite atnaujinimą telefone.';
      });
    } else {
      setState(() {
        _errorMessage =
            'Nepavyko paleisti diegimo (${result.message}). Patikrinkite leidimą diegti programėles iš šio šaltinio.';
      });
    }
  }

  String _formatMegabytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${formatDecimal(mb, decimals: 1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final percentText = _progress != null
        ? '${(_progress! * 100).round()}%'
        : 'Siunčiama...';

    return PopScope(
      canPop: !_isDownloading,
      child: AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.system_update_rounded,
              color: AppColors.accent,
              size: 26,
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Yra nauja versija!',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                'Dabartinė: ${widget.updateInfo.currentVersion} → Nauja: ${widget.updateInfo.latestVersion}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (_isDownloading) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _statusMessage ?? 'Siunčiamas atnaujinimas...',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    percentText,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  backgroundColor: AppColors.surfaceElevated,
                  color: AppColors.accent,
                ),
              ),
              if (_receivedBytes > 0) ...[
                const SizedBox(height: 8),
                Text(
                  _totalBytes > 0
                      ? '${_formatMegabytes(_receivedBytes)} / ${_formatMegabytes(_totalBytes)}'
                      : _formatMegabytes(_receivedBytes),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ] else if (_errorMessage != null) ...[
              Text(
                _errorMessage!,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFFF87171),
                ),
              ),
            ] else if (_statusMessage != null) ...[
              Text(
                _statusMessage!,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ] else ...[
              const Text(
                'Paspaudus „Atnaujinti dabar“, programėlė parsisiųs naują diegimo failą (.apk) tiesiai iš GitHub ir paleis diegimą.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (!_isDownloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                _downloadedFilePath != null ? 'Uždaryti' : 'Vėliau',
              ),
            ),
          if (!_isDownloading && _downloadedFilePath != null)
            FilledButton(
              onPressed: () => _launchInstaller(_downloadedFilePath!),
              child: const Text('Paleisti diegimą'),
            )
          else if (!_isDownloading)
            FilledButton(
              onPressed: _startUpdate,
              child: Text(
                _errorMessage != null ? 'Bandyti dar kartą' : 'Atnaujinti dabar',
              ),
            ),
        ],
      ),
    );
  }
}
