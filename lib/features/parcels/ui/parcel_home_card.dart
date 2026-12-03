import 'package:flutter/material.dart';

import '../data/parcels_api.dart';

/// Home entry for «توصيل الأغراض».
class ParcelHomeCard extends StatelessWidget {
  const ParcelHomeCard({super.key, required this.onTap});

  final VoidCallback onTap;

  static const _a = Color(0xFF1B5E8A);
  static const _b = Color(0xFF2E86C1);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label:
          'توصيل الأغراض، نوصل غرضك لأي شخص بـ ${parcelMoney(parcelTotal)}',
      child: Material(
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        elevation: 2,
        shadowColor: Colors.black26,
        child: InkWell(
          key: const ValueKey('home-parcel-card'),
          onTap: onTap,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [_a, _b]),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Text('📦', style: TextStyle(fontSize: 28)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'توصيل الأغراض',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'نستلم غرضك من بابك ونوصله لأي شخص • ${parcelMoney(parcelTotal)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const CircleAvatar(
                    radius: 15,
                    backgroundColor: Colors.white,
                    child: Icon(Icons.chevron_left_rounded, color: _a),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
