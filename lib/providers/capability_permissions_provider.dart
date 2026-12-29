import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../services/capability_permissions.dart';
import 'assistant_provider.dart';

final capabilityPermissionsRevisionProvider = StateProvider<int>((ref) => 0);

final effectiveAssistantSkillIdsProvider =
    FutureProvider.family<Set<String>, String>((ref, assistantId) async {
      ref.watch(capabilityPermissionsRevisionProvider);
      final assistant = ref
          .watch(assistantProvider)
          .where((item) => item.id == assistantId)
          .firstOrNull;
      if (assistant == null) return const {};
      return CapabilityPermissionStore.instance.allowedSkillIdsFor(assistant);
    });
