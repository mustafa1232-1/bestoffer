import 'section_availability_models.dart';

class SectionAvailabilityRegistry {
  static Map<String, SectionAvailabilityEntry> _entries =
      <String, SectionAvailabilityEntry>{};

  static void replaceAll(Iterable<SectionAvailabilityEntry> entries) {
    _entries = {
      for (final entry in entries) entry.sectionKey.trim().toLowerCase(): entry,
    };
  }

  static SectionAvailabilityEntry? get(String sectionKey) {
    final entry = _entries[sectionKey.trim().toLowerCase()];
    return entry == null ? null : applySectionStorePolicy(entry);
  }

  static SectionAvailabilityEntry getOrDefault(
    String sectionKey, {
    String? displayName,
  }) {
    return get(sectionKey) ??
        applySectionStorePolicy(
          fallbackOpenSectionEntry(sectionKey, displayName: displayName),
        );
  }

  static bool isOpen(String sectionKey) => getOrDefault(sectionKey).isOpen;

  static Map<String, SectionAvailabilityEntry> snapshot() =>
      Map<String, SectionAvailabilityEntry>.unmodifiable(_entries);
}
