import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/order_model.dart';
import '../../../../data/models/partner_model.dart';
import '../../../../providers/cart_provider.dart';
import '../../../../providers/return_order_provider.dart';
import '../../../../providers/session_provider.dart';

/// M3.3 — Return / Refund DraggableScrollableSheet modal.
///
/// Shows:
/// - Selected lines with qty steppers bounded by refundableQty
/// - Payout tender selector: Cash / Bank / bKash
/// - Total refund summary in whole BDT
/// - Confirm button with loading state + re-entrancy guard
class ReturnProcessBottomSheet extends ConsumerStatefulWidget {
  final OrderModel order;

  const ReturnProcessBottomSheet({super.key, required this.order});

  @override
  ConsumerState<ReturnProcessBottomSheet> createState() =>
      _ReturnProcessBottomSheetState();
}

class _ReturnProcessBottomSheetState
    extends ConsumerState<ReturnProcessBottomSheet> {
  /// False = standard refund payout; True = product replacement with automatic
  /// Customer Account balance adjustment (BUG-017).
  bool _isReplacementMode = false;

  List<_TenderOption> _resolveTenders(PosSessionState sessionState) {
    final cashId = sessionState.resolveCashMethodId();
    final bankId = sessionState.resolveNonCashMethodId();
    final customerAccountId = sessionState.resolveCustomerAccountMethodId();

    final seen = <int>{};
    final list = <_TenderOption>[];

    void addIfUnique(_TenderOption opt) {
      if (seen.add(opt.id)) list.add(opt);
    }

    addIfUnique(_TenderOption(
      id: cashId,
      labelBn: 'নগদ',
      labelEn: 'Cash',
      icon: Icons.payments_rounded,
    ));
    addIfUnique(_TenderOption(
      id: bankId,
      labelBn: 'কার্ড / ব্যাংক',
      labelEn: 'Card / Bank',
      icon: Icons.account_balance_rounded,
    ));
    addIfUnique(_TenderOption(
      id: customerAccountId,
      labelBn: 'কাস্টমার অ্যাকাউন্ট',
      labelEn: 'Customer Account',
      icon: Icons.account_balance_wallet_rounded,
    ));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final isBangla = ref.watch(localeProvider).languageCode == 'bn';
    final returnState = ref.watch(returnOrderProvider);
    final sessionState = ref.watch(sessionProvider);
    final tenders = _resolveTenders(sessionState);
    final customerAccountId = sessionState.resolveCustomerAccountMethodId();
    final selectedLines = _buildSelectedLines(returnState);
    final totalRefund = _calcTotal(selectedLines);
    final canConfirm = !returnState.isSubmitting &&
        returnState.hasSelectedLines &&
        (_isReplacementMode || returnState.paymentMethodId != null);

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppSpacing.radiusSheet),
            ),
          ),
          child: Column(
            children: [
              // Handle
              const SizedBox(height: AppSpacing.sm),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Title
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.statusOutOfStockBg,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusSm),
                      ),
                      child: const Icon(
                        Icons.undo_rounded,
                        color: AppColors.statusOutOfStock,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      isBangla ? 'ফেরত / রিফান্ড' : 'Return / Refund',
                      style: isBangla
                          ? AppTypography.heading2Bengali
                              .copyWith(fontWeight: FontWeight.w800)
                          : AppTypography.heading2
                              .copyWith(fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: AppColors.textSecondary),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.border),

              // Scrollable content
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    // Selected lines
                    if (selectedLines.isEmpty)
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.md),
                        child: Text(
                          isBangla
                              ? 'কোনো পণ্য নির্বাচন করা হয়নি'
                              : 'No items selected',
                          style: AppTypography.bodyRegular
                              .copyWith(color: AppColors.textMuted),
                        ),
                      )
                    else ...[
                      Text(
                        isBangla ? 'নির্বাচিত পণ্য:' : 'Selected items:',
                        style: AppTypography.bodyMedium
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      ...selectedLines.map(
                        (entry) => _SelectedLineRow(
                          line: entry.line,
                          qty: entry.qty,
                          isBangla: isBangla,
                        ),
                      ),
                    ],

                    const SizedBox(height: AppSpacing.md),
                    const Divider(color: AppColors.border),
                    const SizedBox(height: AppSpacing.sm),

                    // Return Mode Switcher: Refund vs Product Replacement (BUG-017)
                    Text(
                      isBangla ? 'ফেরত ধরন:' : 'Return Type:',
                      style: AppTypography.bodyMedium
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: _ModeChoiceCard(
                            icon: Icons.undo_rounded,
                            label: isBangla ? 'রিফান্ড' : 'Refund',
                            selected: !_isReplacementMode,
                            activeColor: AppColors.statusOutOfStock,
                            onTap: () {
                              setState(() => _isReplacementMode = false);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ModeChoiceCard(
                            icon: Icons.swap_horiz_rounded,
                            label: isBangla ? 'পণ্য পরিবর্তন' : 'Replace Product',
                            selected: _isReplacementMode,
                            activeColor: AppColors.emerald,
                            onTap: () {
                              setState(() => _isReplacementMode = true);
                              ref
                                  .read(returnOrderProvider.notifier)
                                  .setPaymentMethod(customerAccountId);
                            },
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: AppSpacing.md),

                    if (_isReplacementMode) ...[
                      // Automatic Customer Account Adjustment Card (zero manual amount entry)
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: AppColors.mint,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(
                            color: AppColors.emerald,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.account_balance_wallet_rounded,
                              color: AppColors.emeraldDark,
                              size: 22,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isBangla
                                        ? 'স্বয়ংক্রিয় কাস্টমার অ্যাকাউন্ট সমন্বয়'
                                        : 'Automatic Customer Account Adjustment',
                                    style: AppTypography.bodyMediumBengali
                                        .copyWith(
                                      color: AppColors.emeraldDark,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    isBangla
                                        ? '${CurrencyFormatter.formatBDT(totalRefund)} স্বয়ংক্রিয়ভাবে কাস্টমার অ্যাকাউন্টে জমা হবে এবং পরিবর্তন অর্ডারের চেকআউটে সমন্বয় হবে। ম্যানুয়াল এন্ট্রির প্রয়োজন নেই।'
                                        : '${CurrencyFormatter.formatBDT(totalRefund)} will be credited to Customer Account and auto-adjusted at replacement checkout. No manual amount entry required.',
                                    style: AppTypography.captionBengali.copyWith(
                                      color: AppColors.textPrimary,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      // Tender selector
                      Text(
                        isBangla ? 'ফেরত পেমেন্ট পদ্ধতি:' : 'Refund via:',
                        style: AppTypography.bodyMedium
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: tenders
                            .map(
                              (t) => Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: _TenderChip(
                                    tender: t,
                                    selected:
                                        returnState.paymentMethodId == t.id,
                                    isBangla: isBangla,
                                    onTap: () => ref
                                        .read(returnOrderProvider.notifier)
                                        .setPaymentMethod(t.id),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],

                    const SizedBox(height: AppSpacing.md),
                    const Divider(color: AppColors.border),
                    const SizedBox(height: AppSpacing.sm),

                    // Error banner
                    if (returnState.error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.statusOutOfStockBg,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusSm),
                          border: Border.all(
                              color: AppColors.statusOutOfStock, width: 1),
                        ),
                        child: Text(
                          returnState.error!,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.statusOutOfStock,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),

                    // Summary
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _isReplacementMode
                              ? (isBangla
                                  ? 'অ্যাকাউন্ট ক্রেডিট (স্বয়ংক্রিয়):'
                                  : 'Auto Account Credit:')
                              : (isBangla
                                  ? 'মোট ফেরত পরিমাণ:'
                                  : 'Total Refund:'),
                          style: AppTypography.bodyMedium
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          CurrencyFormatter.formatBDT(totalRefund),
                          style: AppTypography.heading2.copyWith(
                            color: _isReplacementMode
                                ? AppColors.emeraldDark
                                : AppColors.statusOutOfStock,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: AppSpacing.md),

                    // Confirm button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                          backgroundColor: !canConfirm
                              ? AppColors.border
                              : (_isReplacementMode
                                  ? AppColors.emerald
                                  : AppColors.statusOutOfStock),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                          ),
                        ),
                        onPressed: !canConfirm
                            ? null
                            : () => _confirmReturn(
                                  context,
                                  isBangla,
                                  customerAccountId: customerAccountId,
                                  totalRefund: totalRefund,
                                ),
                        icon: returnState.isSubmitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                _isReplacementMode
                                    ? Icons.swap_horiz_rounded
                                    : Icons.check_circle_rounded,
                                color: Colors.white,
                              ),
                        label: Text(
                          returnState.isSubmitting
                              ? (isBangla ? 'প্রক্রিয়া হচ্ছে…' : 'Processing…')
                              : (_isReplacementMode
                                  ? (isBangla
                                      ? 'পরিবর্তন নিশ্চিত করুন ও বই বাছুন'
                                      : 'Confirm & Select Replacement')
                                  : (isBangla
                                      ? 'রিফান্ড নিশ্চিত করুন'
                                      : 'Confirm Refund')),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmReturn(
    BuildContext context,
    bool isBangla, {
    required int customerAccountId,
    required double totalRefund,
  }) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(returnOrderProvider.notifier);

    if (_isReplacementMode) {
      notifier.setPaymentMethod(customerAccountId);
    }

    final refundOrder = await notifier.submitReturn(
      isReplacement: _isReplacementMode,
    );

    if (!mounted) return;

    if (refundOrder != null) {
      if (_isReplacementMode) {
        final effectivePartnerId = widget.order.partnerId ?? 1;
        final customer = PartnerModel(
          id: effectivePartnerId,
          name: isBangla ? 'কাস্টমার #$effectivePartnerId' : 'Customer #$effectivePartnerId',
        );
        final sourceRef = widget.order.posReference.isNotEmpty
            ? widget.order.posReference
            : (widget.order.name ?? refundOrder.posReference);

        ref.read(cartProvider.notifier).startReplacementCart(
              creditAmount: totalRefund.roundToDouble(),
              sourceOrderRef: sourceRef,
              customer: customer,
            );

        navigator.popUntil((route) => route.isFirst);
        navigator.pushNamed(AppRoutes.catalog);
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: AppColors.emeraldDark,
            behavior: SnackBarBehavior.floating,
            content: Text(
              isBangla
                  ? 'কাস্টমার অ্যাকাউন্টে ${CurrencyFormatter.formatBDT(totalRefund)} জমা হয়েছে। পরিবর্তন বই বেছে নিন — চেকআউটে স্বয়ংক্রিয়ভাবে সমন্বয় হবে।'
                  : '${CurrencyFormatter.formatBDT(totalRefund)} credited to Customer Account. Pick replacement items — balance will auto-adjust at checkout.',
            ),
          ),
        );
      } else {
        // Standard refund — pop sheet + detail, navigate to receipt with isRefund
        navigator.popUntil((route) => route.isFirst);
        navigator.pushNamed(
          AppRoutes.receipt,
          arguments: RefundReceiptArgs(order: refundOrder, isRefund: true),
        );
      }
    }
  }

  List<_LineEntry> _buildSelectedLines(ReturnOrderState state) {
    final original = state.originalOrder;
    if (original == null) return [];

    final result = <_LineEntry>[];
    for (final entry in state.selectedQuantities.entries) {
      if (entry.value <= 0) continue;
      final line = original.lines
          .cast<OrderLineModel?>()
          .firstWhere((l) => l?.id == entry.key, orElse: () => null);
      if (line != null) {
        result.add(_LineEntry(line: line, qty: entry.value));
      }
    }
    return result;
  }

  double _calcTotal(List<_LineEntry> lines) {
    return lines.fold(0.0, (sum, e) {
      final unitPrice = e.line.qty != 0
          ? (e.line.priceSubtotalIncl / e.line.qty).abs()
          : 0.0;
      return sum + unitPrice * e.qty;
    });
  }
}

// ─── Helper types ─────────────────────────────────────────────────────────────

class _LineEntry {
  final OrderLineModel line;
  final double qty;

  const _LineEntry({required this.line, required this.qty});
}

class _TenderOption {
  final int id;
  final String labelBn;
  final String labelEn;
  final IconData icon;

  const _TenderOption({
    required this.id,
    required this.labelBn,
    required this.labelEn,
    required this.icon,
  });
}

// ─── Sub-widgets ─────────────────────────────────────────────────────────────

class _SelectedLineRow extends StatelessWidget {
  final OrderLineModel line;
  final double qty;
  final bool isBangla;

  const _SelectedLineRow({
    required this.line,
    required this.qty,
    required this.isBangla,
  });

  @override
  Widget build(BuildContext context) {
    final unitPrice =
        line.qty != 0 ? (line.priceSubtotalIncl / line.qty).abs() : 0.0;
    final lineTotal = unitPrice * qty;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line.productName,
              style: isBangla
                  ? AppTypography.bodyMediumBengali
                  : AppTypography.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            '× ${qty.toInt()}',
            style:
                AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            CurrencyFormatter.formatBDT(lineTotal),
            style: AppTypography.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.statusOutOfStock,
            ),
          ),
        ],
      ),
    );
  }
}

class _TenderChip extends StatelessWidget {
  final _TenderOption tender;
  final bool selected;
  final bool isBangla;
  final VoidCallback onTap;

  const _TenderChip({
    required this.tender,
    required this.selected,
    required this.isBangla,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.mint : AppColors.canvas,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          border: Border.all(
            color: selected ? AppColors.emerald : AppColors.border,
            width: 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              tender.icon,
              size: 20,
              color: selected ? AppColors.emerald : AppColors.textSecondary,
            ),
            const SizedBox(height: 4),
            Text(
              isBangla ? tender.labelBn : tender.labelEn,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.emerald : AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChoiceCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  const _ModeChoiceCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? activeColor.withValues(alpha: 0.12) : AppColors.canvas,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          border: Border.all(
            color: selected ? activeColor : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? activeColor : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? activeColor : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Public type alias used by OrderSuccessReceiptScreen to decode args.
class RefundReceiptArgs {
  final OrderModel order;
  final bool isRefund;

  const RefundReceiptArgs({required this.order, required this.isRefund});
}
