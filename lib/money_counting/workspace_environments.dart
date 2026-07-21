import 'package:flutter/material.dart';

/// Identifiers for branch workspace environments.
enum WorkspaceEnvironmentId {
  bedroomDesk,
  smallShopOffice,
  currencyExchange,
  bankCountingRoom,
  secureCashFacility,
  privateVault,
}

/// Color / lighting theme for one workspace.
class WorkspaceEnvironmentTheme {
  const WorkspaceEnvironmentTheme({
    required this.gradientTop,
    required this.gradientMid,
    required this.gradientBottom,
    required this.surface,
    required this.surfaceEdge,
    required this.accent,
    required this.accentMuted,
    required this.decoration,
    required this.hudScrim,
  });

  final Color gradientTop;
  final Color gradientMid;
  final Color gradientBottom;
  final Color surface;
  final Color surfaceEdge;
  final Color accent;
  final Color accentMuted;
  final Color decoration;
  final Color hudScrim;
}

/// Machine casing style keyed to workspace professionalism.
enum MachineHousingStyle {
  compact,
  consumer,
  professional,
  institutional,
  industrial,
  premium,
}

/// Central definition for one workspace environment.
class WorkspaceEnvironmentDefinition {
  const WorkspaceEnvironmentDefinition({
    required this.id,
    required this.displayName,
    required this.subtitle,
    required this.minBranchNumber,
    required this.theme,
    required this.housingStyle,
    required this.securityLevel,
  });

  final WorkspaceEnvironmentId id;
  final String displayName;
  final String subtitle;
  final int minBranchNumber;
  final WorkspaceEnvironmentTheme theme;
  final MachineHousingStyle housingStyle;

  /// 0 = personal, 5 = vault-grade.
  final int securityLevel;
}

/// Resolves branch number → workspace environment.
class WorkspaceEnvironmentResolver {
  WorkspaceEnvironmentResolver._();

  static const List<WorkspaceEnvironmentDefinition> ordered = [
    bedroomDesk,
    smallShopOffice,
    currencyExchange,
    bankCountingRoom,
    secureCashFacility,
    privateVault,
  ];

  static const WorkspaceEnvironmentDefinition bedroomDesk =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.bedroomDesk,
    displayName: 'Bedroom Desk',
    subtitle: 'A quiet start at home',
    minBranchNumber: 1,
    housingStyle: MachineHousingStyle.compact,
    securityLevel: 0,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFFEDE6D8),
      gradientMid: Color(0xFFDCCFBA),
      gradientBottom: Color(0xFFC8B89E),
      surface: Color(0xFFB08968),
      surfaceEdge: Color(0xFF8B6A4A),
      accent: Color(0xFFD4A574),
      accentMuted: Color(0xFFA67C52),
      decoration: Color(0xFF6B5344),
      hudScrim: Color(0x66EDE6D8),
    ),
  );

  static const WorkspaceEnvironmentDefinition smallShopOffice =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.smallShopOffice,
    displayName: 'Small Shop Office',
    subtitle: 'A tidy back-office desk',
    minBranchNumber: 2,
    housingStyle: MachineHousingStyle.consumer,
    securityLevel: 1,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFFE4EDE2),
      gradientMid: Color(0xFFC9D8C4),
      gradientBottom: Color(0xFFAFC0A8),
      surface: Color(0xFF9A8B78),
      surfaceEdge: Color(0xFF7A6D5C),
      accent: Color(0xFF6B8F71),
      accentMuted: Color(0xFF557A5C),
      decoration: Color(0xFF4A5C48),
      hudScrim: Color(0x66E4EDE2),
    ),
  );

  static const WorkspaceEnvironmentDefinition currencyExchange =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.currencyExchange,
    displayName: 'Currency Exchange',
    subtitle: 'Bright service counter',
    minBranchNumber: 3,
    housingStyle: MachineHousingStyle.professional,
    securityLevel: 2,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFFE2EAF0),
      gradientMid: Color(0xFFC5D4DF),
      gradientBottom: Color(0xFFA8BCC9),
      surface: Color(0xFF8FA4B0),
      surfaceEdge: Color(0xFF6F8490),
      accent: Color(0xFF5B8FA8),
      accentMuted: Color(0xFF457286),
      decoration: Color(0xFF3D5563),
      hudScrim: Color(0x66E2EAF0),
    ),
  );

  static const WorkspaceEnvironmentDefinition bankCountingRoom =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.bankCountingRoom,
    displayName: 'Bank Counting Room',
    subtitle: 'Institutional cash desk',
    minBranchNumber: 4,
    housingStyle: MachineHousingStyle.institutional,
    securityLevel: 3,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFFD8DEE4),
      gradientMid: Color(0xFFB8C2CC),
      gradientBottom: Color(0xFF97A4B1),
      surface: Color(0xFF7E8B96),
      surfaceEdge: Color(0xFF5F6B75),
      accent: Color(0xFF4A6B82),
      accentMuted: Color(0xFF385568),
      decoration: Color(0xFF33404A),
      hudScrim: Color(0x66D8DEE4),
    ),
  );

  static const WorkspaceEnvironmentDefinition secureCashFacility =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.secureCashFacility,
    displayName: 'Secure Cash Facility',
    subtitle: 'High-volume processing floor',
    minBranchNumber: 5,
    housingStyle: MachineHousingStyle.industrial,
    securityLevel: 4,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFFCFD4D6),
      gradientMid: Color(0xFFADB4B7),
      gradientBottom: Color(0xFF8A9296),
      surface: Color(0xFF6E767A),
      surfaceEdge: Color(0xFF52595C),
      accent: Color(0xFF5A6E78),
      accentMuted: Color(0xFF44555C),
      decoration: Color(0xFF2F383C),
      hudScrim: Color(0x66CFD4D6),
    ),
  );

  static const WorkspaceEnvironmentDefinition privateVault =
      WorkspaceEnvironmentDefinition(
    id: WorkspaceEnvironmentId.privateVault,
    displayName: 'Private Vault',
    subtitle: 'Premium secured chamber',
    minBranchNumber: 6,
    housingStyle: MachineHousingStyle.premium,
    securityLevel: 5,
    theme: WorkspaceEnvironmentTheme(
      gradientTop: Color(0xFF2C3238),
      gradientMid: Color(0xFF1E2428),
      gradientBottom: Color(0xFF14181B),
      surface: Color(0xFF3A4046),
      surfaceEdge: Color(0xFF252A2E),
      accent: Color(0xFFC4A35A),
      accentMuted: Color(0xFF9A7E3F),
      decoration: Color(0xFF8A7340),
      hudScrim: Color(0x662C3238),
    ),
  );

  /// Active environment for [branchNumber] (Branch 6+ → Private Vault).
  static WorkspaceEnvironmentDefinition forBranch(int branchNumber) {
    final branch = branchNumber < 1 ? 1 : branchNumber;
    WorkspaceEnvironmentDefinition current = bedroomDesk;
    for (final env in ordered) {
      if (branch >= env.minBranchNumber) {
        current = env;
      }
    }
    return current;
  }

  /// Capped visual Reputation marker count (decorative only).
  static int reputationMarkerCount(int reputationPoints) {
    if (reputationPoints <= 0) return 0;
    if (reputationPoints <= 2) return 1;
    if (reputationPoints <= 5) return 2;
    if (reputationPoints <= 9) return 3;
    return 4; // premium emblem tier
  }
}
