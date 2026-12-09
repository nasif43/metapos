import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/services/receipt_pdf_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/user_error_message.dart';
import '../../data/models/order_model.dart';

/// Action bar for generated receipts: Print (Android/OS Print), Share, and Download PDF.
class ReceiptActionBar extends StatefulWidget {
  final OrderModel order;
  final String? storeName;
  final String? cashierName;
  final String? customerName;
  final bool isRefund;
  final bool isBangla;

  const ReceiptActionBar({
    super.key,
    required this.order,
    this.storeName,
    this.cashierName,
    this.customerName,
    this.isRefund = false,
    this.isBangla = false,
  });

  @override
  State<ReceiptActionBar> createState() => _ReceiptActionBarState();
}

class _ReceiptActionBarState extends State<ReceiptActionBar> {
  String? _busyAction;

  Future<void> _runAction(String actionKey, Future<void> Function() task) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = actionKey);
    try {
      await task();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              UserErrorMessage.format(e, isBangla: widget.isBangla),
            ),
            backgroundColor: AppColors.statusOutOfStock,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _busyAction = null);
      }
    }
  }

  Future<void> _onPrint() => _runAction('print', () async {
        await ReceiptPdfService.printReceipt(
          widget.order,
          storeName: widget.storeName,
          cashierName: widget.cashierName,
          customerName: widget.customerName,
          isRefund: widget.isRefund,
        );
      });

  Future<void> _onShare() => _runAction('share', () async {
        await ReceiptPdfService.shareReceipt(
          widget.order,
          storeName: widget.storeName,
          cashierName: widget.cashierName,
          customerName: widget.customerName,
          isRefund: widget.isRefund,
        );
      });

  Future<void> _onDownloadPdf() => _runAction('pdf', () async {
        final messenger = ScaffoldMessenger.of(context);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    widget.isBangla
                        ? 'পিডিএফ ডাউনলোড হচ্ছে...'
                        : 'Downloading PDF...',
                  ),
                ],
              ),
              duration: const Duration(seconds: 10),
            ),
          );

        final savedPath = await ReceiptPdfService.downloadReceiptPdf(
          widget.order,
          storeName: widget.storeName,
          cashierName: widget.cashierName,
          customerName: widget.customerName,
          isRefund: widget.isRefund,
        );
        if (!mounted) return;
        final fileName = p.basename(savedPath);
        final inDownloads =
            savedPath.contains('Download') || savedPath.startsWith('content://');
        final locationLabel = inDownloads
            ? (widget.isBangla ? 'Downloads ফোল্ডারে সংরক্ষিত হয়েছে' : 'Saved to Downloads')
            : (widget.isBangla ? 'অ্যাপ ডকুমেন্টসে সংরক্ষিত হয়েছে' : 'Saved to App Documents');
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('$locationLabel: $fileName'),
              backgroundColor: AppColors.emerald,
              duration: const Duration(seconds: 4),
            ),
          );
      });

  @override
  Widget build(BuildContext context) {
    final isBangla = widget.isBangla;
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            icon: Icons.print_rounded,
            label: isBangla ? 'প্রিন্ট' : 'Print',
            isBusy: _busyAction == 'print',
            enabled: _busyAction == null,
            onPressed: _onPrint,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: _ActionButton(
            icon: Icons.share_rounded,
            label: isBangla ? 'শেয়ার' : 'Share',
            isBusy: _busyAction == 'share',
            enabled: _busyAction == null,
            onPressed: _onShare,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: _ActionButton(
            icon: Icons.picture_as_pdf_rounded,
            label: _busyAction == 'pdf'
                ? (isBangla ? 'হচ্ছে...' : 'Saving...')
                : (isBangla ? 'পিডিএফ' : 'PDF'),
            isBusy: _busyAction == 'pdf',
            enabled: _busyAction == null,
            onPressed: _onDownloadPdf,
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isBusy;
  final bool enabled;
  final VoidCallback onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.isBusy,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        foregroundColor: AppColors.deepSlate,
        backgroundColor: AppColors.surface,
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
      ),
      onPressed: enabled ? onPressed : null,
      icon: isBusy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 18, color: AppColors.emerald),
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: AppTypography.caption.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
