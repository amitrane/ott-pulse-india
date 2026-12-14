// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ott_platform.dart';
import '../providers/releases_provider.dart';

class OttFilterBar extends ConsumerWidget {
  const OttFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedPlatformsProvider);
    final selectedLanguage = ref.watch(selectedLanguageProvider);

    void togglePlatform(OttPlatform platform) {
      final next = Set<OttPlatform>.from(selected);
      if (!next.add(platform)) {
        next.remove(platform);
      }
      ref.read(selectedPlatformsProvider.notifier).state = next;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: const Text('All OTTs'),
                  selected: selected.isEmpty,
                  onSelected: (_) =>
                      ref.read(selectedPlatformsProvider.notifier).state = {},
                ),
              ),
              ...OttPlatform.values.map((platform) {
                final isSelected = selected.contains(platform);
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(platform.label),
                    selected: isSelected,
                    selectedColor: platform.brandColor.withAlpha(61),
                    checkmarkColor: platform.brandColor,
                    onSelected: (_) => togglePlatform(platform),
                  ),
                );
              }),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All Languages'),
                  selected: selectedLanguage == null,
                  onSelected: (_) =>
                      ref.read(selectedLanguageProvider.notifier).state = null,
                ),
              ),
              ...supportedLanguages.map((lang) {
                final isSelected = selectedLanguage == lang;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(lang),
                    selected: isSelected,
                    onSelected: (_) {
                      ref.read(selectedLanguageProvider.notifier).state =
                          isSelected ? null : lang;
                    },
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
