import 'package:flutter/material.dart';

enum OtpDeliveryChannel {
  whatsapp('whatsapp'),
  sms('sms');

  const OtpDeliveryChannel(this.apiValue);

  final String apiValue;

  String get label => switch (this) {
    OtpDeliveryChannel.whatsapp => 'واتساب',
    OtpDeliveryChannel.sms => 'SMS',
  };

  String get destinationLabel => switch (this) {
    OtpDeliveryChannel.whatsapp => 'عبر واتساب',
    OtpDeliveryChannel.sms => 'برسالة SMS',
  };
}

class OtpDeliveryChannelSelector extends StatelessWidget {
  const OtpDeliveryChannelSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final OtpDeliveryChannel value;
  final ValueChanged<OtpDeliveryChannel> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'اختر طريقة استلام الرمز',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        SegmentedButton<OtpDeliveryChannel>(
          segments: const [
            ButtonSegment(
              value: OtpDeliveryChannel.whatsapp,
              icon: Icon(Icons.chat_outlined),
              label: Text('واتساب'),
            ),
            ButtonSegment(
              value: OtpDeliveryChannel.sms,
              icon: Icon(Icons.sms_outlined),
              label: Text('SMS'),
            ),
          ],
          selected: {value},
          onSelectionChanged: enabled
              ? (selection) => onChanged(selection.first)
              : null,
          showSelectedIcon: true,
        ),
      ],
    );
  }
}

Future<OtpDeliveryChannel?> showOtpDeliveryChannelPicker(BuildContext context) {
  var selected = OtpDeliveryChannel.whatsapp;
  return showDialog<OtpDeliveryChannel>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('تأكيد رقم الهاتف'),
        content: OtpDeliveryChannelSelector(
          value: selected,
          onChanged: (value) => setState(() => selected = value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, selected),
            child: const Text('إرسال الرمز'),
          ),
        ],
      ),
    ),
  );
}
