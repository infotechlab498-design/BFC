import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

Future<void> showOrderChatDialog(
  BuildContext context,
  WidgetRef ref,
  String orderUuid,
  String orderCode,
) async {
  var chat = const OrderChatState();
  final repo = ref.read(bfcRepositoryProvider);
  if (repo.isConfigured) {
    try {
      chat = await repo.fetchOrderChat(orderUuid);
    } catch (error) {
      ref.read(appControllerProvider.notifier).showMessage('$error');
    }
  }
  if (!context.mounted) return;
  final draft = TextEditingController();
  await showDialog<void>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text('Rider Chat • #$orderCode'),
            content: SizedBox(
              width: BfcResponsive.clampDialogWidth(context, 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chat.chatOpen && chat.canSend
                        ? 'Active delivery chat between customer and assigned rider only.'
                        : 'Chat is closed (${chat.orderStatus.replaceAll('_', ' ')}). History is preserved read-only.',
                    style: const TextStyle(
                      color: BfcColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(
                      minHeight: 120,
                      maxHeight: 260,
                    ),
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    color: BfcColors.background,
                    child: chat.messages.isEmpty
                        ? const Text('No messages yet.')
                        : ListView(
                            children: [
                              for (final message in chat.messages)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: message.isMine
                                        ? BfcColors.redSoft
                                        : BfcColors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: BfcColors.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${message.senderRole} • ${message.sentTime}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: message.isMine
                                              ? BfcColors.red
                                              : BfcColors.mutedText,
                                        ),
                                      ),
                                      Text(message.body),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  if (chat.chatOpen && chat.canSend)
                    TextField(
                      controller: draft,
                      maxLength: 1000,
                      minLines: 2,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Message'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
              if (chat.chatOpen && chat.canSend)
                FilledButton(
                  onPressed: () async {
                    final text = draft.text.trim();
                    if (text.isEmpty) return;
                    try {
                      await repo.sendOrderChatMessage(orderUuid, text);
                      chat = await repo.fetchOrderChat(orderUuid);
                      draft.clear();
                      setState(() {});
                    } catch (error) {
                      ref
                          .read(appControllerProvider.notifier)
                          .showMessage('$error');
                    }
                  },
                  child: const Text('Send'),
                ),
            ],
          );
        },
      );
    },
  );
  draft.dispose();
}
