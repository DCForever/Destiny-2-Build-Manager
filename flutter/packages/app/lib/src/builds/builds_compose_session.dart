/// Shared builds list + compose session (mobile / Windows / web hosts).
///
/// Soft guidance never auto-applies. Hosts wrap with ChangeNotifier.
library;

import 'package:destiny2_db/destiny2_db.dart' hide Build, SetItem, Synergy, SynergyLink;
import 'package:destiny2_domain/destiny2_domain.dart';

import '../attachment_use_cases.dart';
import '../build_use_cases.dart';
import '../coverage_use_cases.dart';
import '../designation_chrome.dart';
import '../errors.dart';
import '../mappers.dart';
import '../presentation/finish_gaps_format.dart';
import '../presentation/soft_guidance_format.dart';
import '../presentation/three_gate_readiness.dart';
import '../presentation/variant_compose_format.dart';
import '../set_library_presentation.dart';
import '../set_use_cases.dart';
import '../variant_use_cases.dart';

/// Draft synergy type for create UI.
class DraftSynergyType {
  const DraftSynergyType({required this.type, this.subType});

  final String type;
  final String? subType;

  SynergyTypeDesignation toDomain() => SynergyTypeDesignation(
        type: SynergyType(type.trim()),
        subType: () {
          final s = subType?.trim();
          if (s == null || s.isEmpty) return null;
          return s;
        }(),
      );

  String get designationKey => designationWireKey(type, subType);
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DraftSynergyType &&
        other.type == type &&
        other.subType == subType;
  }

  @override
  int get hashCode => Object.hash(type, subType);
}

/// One expanded equipment slot pin for compose display (DART-041).
class SlotPinView {
  const SlotPinView({
    required this.slot,
    required this.itemHash,
    required this.itemName,
    required this.setId,
    required this.attachmentMode,
    this.instanceId,
    this.setItemId,
  });

  final String slot;
  final int itemHash;
  final String itemName;
  final String setId;
  final String attachmentMode;
  final String? instanceId;
  final String? setItemId;

  String get pinLabel => formatSlotPinLabel(instanceId);
  String get pinDetail => formatSlotPinDetail(instanceId);
  bool get isLive => attachmentMode == AttachmentMode.live.wireName;
  bool get canEditPin => isLive && setItemId != null;
}

/// Attachment row with resolved set name for UI.
class AttachmentView {
  const AttachmentView({
    required this.record,
    this.setName,
    this.setType,
  });

  final AttachmentRecord record;
  final String? setName;
  final String? setType;

  String get summary => formatAttachmentSummary(
        setId: record.setId,
        setName: setName,
        mode: record.mode,
      );
}

/// Optional host-specific library user resolution (signed-in membership, etc.).
typedef LibraryUserIdResolver = Future<int> Function();

/// Shared builds list + variant compose orchestration.
///
/// Soft guidance never auto-applies; hard DBR blocks stay hard.
/// Hosts wrap with ChangeNotifier and may inject [userIdResolver].
class BuildsComposeSession {
  BuildsComposeSession({
    required this.db,
    this.userIdResolver,
  });

  final AppDatabase db;

  /// When set, used by [resolveLibraryUserId] instead of offline local user only.
  final LibraryUserIdResolver? userIdResolver;

  final List<void Function()> _listeners = <void Function()>[];
  bool _disposed = false;
  int _selectionEpoch = 0;

  bool _isCurrent(int epoch) => !_disposed && epoch == _selectionEpoch;

  void addListener(void Function() l) {
    if (_disposed) return;
    _listeners.add(l);
  }

  void removeListener(void Function() l) => _listeners.remove(l);
  void notifyListeners() {
    if (_disposed) return;
    for (final l in List<void Function()>.of(_listeners)) {
      l();
    }
  }

  void dispose() {
    _disposed = true;
    _selectionEpoch += 1;
    _listeners.clear();
  }

  /// Hosts may surface identity / finish errors without owning compose state.
  void reportError(String? message) {
    if (_disposed) return;
    _error = message;
    notifyListeners();
  }

  /// Reload build detail + compose for the current selection (post-mutation).
  Future<void> reloadSelectedCompose({String? preferredVariantId}) async {
    final sel = _selected;
    final uid = _userId;
    if (sel == null || uid == null || _disposed) return;
    final epoch = ++_selectionEpoch;
    final targetVariantId = preferredVariantId ?? _selectedVariant?.id;
    final detail = await getBuildDetail(db, uid, sel.build.id);
    if (!_isCurrent(epoch)) return;
    _selected = detail;
    if (detail != null) {
      await _syncComposeAfterBuildLoad(
        detail,
        preferredVariantId: targetVariantId,
        epoch: epoch,
      );
    } else {
      _clearCompose();
    }
    if (!_isCurrent(epoch)) return;
    notifyListeners();
  }

  /// Reload builds list without clearing selection when possible.
  Future<void> reloadBuildList() async {
    if (_disposed) return;
    final uid = _userId ?? await resolveLibraryUserId();
    if (_disposed) return;
    _userId = uid;
    final list = await listUserBuilds(db, uid);
    if (_disposed) return;
    _builds = list;
    notifyListeners();
  }

  int? _userId;
  List<BuildRecord> _builds = const [];
  BuildDetail? _selected;
  String? _error;
  bool _loading = false;

  /// Draft synergy types for the create form.
  List<DraftSynergyType> _createDraftTypes = const [];

  // --- Compose state (DART-041) ---
  VariantRecord? _selectedVariant;
  List<AttachmentView> _attachments = const [];
  List<SlotPinView> _slotPins = const [];
  List<SetRecord> _attachableSets = const [];

  // --- Soft guidance (display only; never auto-applies) ---
  CoverageQueryResult? _coverage;
  SoftStatTargets _softStatTargets = const SoftStatTargets();

  /// Three-gate readiness (compose / required / equip) — display + default hard.
  ThreeGateStatus? _threeGate;

  /// Optional estimate for soft-stat warnings (tests may inject).
  StatEstimate? softStatEstimateOverride;

  /// Optional weapon element map for soft coverage (tests inject).
  Map<int, String>? coverageWeaponElementByHash;

  /// Optional set-bonus index for soft coverage (tests inject).
  Map<int, SetBonusRecord>? coverageSetBonusByItemHash;

  int? get userId => _userId;
  List<BuildRecord> get builds => List.unmodifiable(_builds);
  BuildDetail? get selected => _selected;
  String? get error => _error;
  bool get loading => _loading;
  List<DraftSynergyType> get createDraftTypes =>
      List.unmodifiable(_createDraftTypes);

  VariantRecord? get selectedVariant => _selectedVariant;
  List<VariantRecord> get variants => _selected?.variants ?? const [];
  List<AttachmentView> get attachments => List.unmodifiable(_attachments);
  List<SlotPinView> get slotPins => List.unmodifiable(_slotPins);
  List<SetRecord> get attachableSets => List.unmodifiable(_attachableSets);

  CoverageQueryResult? get coverage => _coverage;
  CoverageResult get coverageResult =>
      _coverage?.coverage ?? CoverageResult.empty;
  List<SynergyCoverageRow> get synergyCoverageRows =>
      List.unmodifiable(coverageResult.synergies);
  List<SetBonusSoftRow> get setBonusSoftRows =>
      List.unmodifiable(coverageResult.setBonuses);
  List<ElementSoftMismatch> get elementSoftMismatches =>
      List.unmodifiable(coverageResult.elementMismatches);
  List<SoftStatWarningRow> get softStatWarnings =>
      List.unmodifiable(coverageResult.softStats);
  SoftStatTargets get softStatTargets => _softStatTargets;
  String get softStatTargetsSummary =>
      formatSoftStatTargetsSummary(_softStatTargets);
  bool get hasSoftMisses => _coverage?.hasSoftMisses ?? false;
  String get softGuidanceAdvisory => kSoftGuidanceAdvisoryCaption;

  /// Three-gate chips (BR-VAR-041). Soft never disables Save on non-default.
  ThreeGateStatus? get threeGate => _threeGate;

  /// Pure finish-gap readiness for selected variant (DART-057 display).
  /// Soft never auto-applies; equip CTAs are N/A on mobile.
  FinishGapsResult? get finishGaps {
    final v = _selectedVariant;
    if (v == null) return null;
    final attIns = <FinishAttachmentInput>[];
    for (final a in _attachments) {
      final type = SetType.tryParse(a.setType ?? '');
      if (type == null) continue;
      attIns.add(
        FinishAttachmentInput(
          setId: a.record.setId,
          mode: finishAttachmentModeFromWire(a.record.mode),
          setType: type,
          setName: a.setName,
        ),
      );
    }
    final equipment = <String, FinishEquipmentClaim?>{
      for (final pin in _slotPins)
        pin.slot: FinishEquipmentClaim(
          slot: pin.slot,
          itemHash: pin.itemHash,
          itemName: pin.itemName,
          instanceId: pin.instanceId,
        ),
    };
    final hasMod = _attachments.any(
      (a) => (a.setType ?? '') == SetType.mod.wireName,
    );
    return evaluateFinishGaps(
      buildFinishGapsInput(
        variantId: v.id,
        isDefaultVariant: v.isDefault,
        attachments: attIns,
        equipment: equipment,
        hasModCoverage: hasMod,
      ),
    );
  }

  String titleOf(BuildRecord b) {
    final n = b.name.trim();
    return n.isEmpty ? 'Untitled build' : n;
  }

  String synergySummaryOf(BuildRecord b) => b.synergyTypes
      .map((d) => designationWireKey(d.type, d.subType))
      .join(', ');

  String exoticsSummaryOf(BuildRecord b) {
    final parts = <String>[
      if ((b.exoticArmorName ?? '').trim().isNotEmpty) b.exoticArmorName!.trim(),
      if ((b.exoticWeaponName ?? '').trim().isNotEmpty)
        b.exoticWeaponName!.trim(),
    ];
    return parts.join(' · ');
  }

  String identitySummaryOf(BuildRecord b) {
    final parts = <String>[
      if (b.className.trim().isNotEmpty) b.className.trim(),
      if ((b.pinnedSuper ?? '').trim().isNotEmpty) b.pinnedSuper!.trim(),
    ];
    return parts.join(' · ');
  }

  /// Resolve local library user and load builds list via shared use cases.
  Future<void> refresh() async {
    if (_disposed) return;
    final selectionEpoch = _selectionEpoch;
    final selectedId = _selected?.build.id;
    final priorVariantId = _selectedVariant?.id;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final uid = await resolveLibraryUserId();
      if (_disposed) return;
      _userId = uid;
      final builds = await listUserBuilds(db, uid);
      if (_disposed) return;
      _builds = builds;
      if (selectedId != null && _isCurrent(selectionEpoch)) {
        final next = await getBuildDetail(db, uid, selectedId);
        if (_isCurrent(selectionEpoch)) {
          _selected = next;
          if (next != null) {
            await _syncComposeAfterBuildLoad(
              next,
              preferredVariantId: priorVariantId,
              epoch: selectionEpoch,
            );
          } else {
            _clearCompose();
          }
        }
      }
      if (_disposed) return;
      _loading = false;
      notifyListeners();
    } catch (e) {
      if (_disposed) return;
      _loading = false;
      _error = e.toString();
      notifyListeners();
    }
  }

  Future<int> resolveLibraryUserId() async {
    final custom = userIdResolver;
    if (custom != null) return custom();
    final local = await ensureUser(
      db,
      bungieMembershipId: kLocalLibraryMembershipId,
      membershipType: 0,
      displayName: 'Local library',
    );
    return local.id;
  }

  /// Alias for hosts that use selectBuild(null) semantics.
  Future<void> selectBuild(String? buildId) async {
    if (buildId == null) {
      clearSelection();
      return;
    }
    await openBuild(buildId);
  }

  /// Load detail for [buildId] via [getBuildDetail] (Focus Swap target).
  Future<BuildDetail?> openBuild(String buildId) async {
    if (_disposed) return null;
    final epoch = ++_selectionEpoch;
    _error = null;
    try {
      final uid = _userId ?? await resolveLibraryUserId();
      if (!_isCurrent(epoch)) return null;
      _userId = uid;
      final detail = await getBuildDetail(db, uid, buildId);
      if (!_isCurrent(epoch)) return null;
      _selected = detail;
      if (detail != null) {
        await _syncComposeAfterBuildLoad(detail, epoch: epoch);
      } else {
        _clearCompose();
      }
      if (!_isCurrent(epoch)) return null;
      notifyListeners();
      return detail;
    } catch (e) {
      if (!_isCurrent(epoch)) return null;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  void clearSelection() {
    _selectionEpoch += 1;
    _selected = null;
    _clearCompose();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Create build (DART-041)
  // ---------------------------------------------------------------------------

  void addCreateDraftType(String type, [String? subType]) {
    final draft = DraftSynergyType(type: type.trim(), subType: subType);
    if (draft.type.isEmpty) return;
    if (_createDraftTypes.any((d) => d.designationKey == draft.designationKey)) {
      return;
    }
    _createDraftTypes = [..._createDraftTypes, draft];
    notifyListeners();
  }

  void removeCreateDraftTypeAt(int index) {
    if (index < 0 || index >= _createDraftTypes.length) return;
    final next = List<DraftSynergyType>.from(_createDraftTypes)..removeAt(index);
    _createDraftTypes = next;
    notifyListeners();
  }

  void clearCreateDraftTypes() {
    if (_createDraftTypes.isEmpty) return;
    _createDraftTypes = const [];
    notifyListeners();
  }

  /// Create build; selects it on success. Returns error message or null.
  ///
  /// On success [selected] is the new build (caller may Focus Swap to detail).
  Future<String?> createBuild({
    String? name,
    required GuardianClass className,
    int? exoticArmorHash,
    String? exoticArmorName,
    int? exoticWeaponHash,
    String? exoticWeaponName,
    String? pinnedSuper,
    List<DraftSynergyType>? synergyTypes,
  }) async {
    final types = synergyTypes ?? _createDraftTypes;
    if (types.isEmpty) {
      const msg = 'At least one synergy type is required';
      _error = msg;
      notifyListeners();
      return msg;
    }
    try {
      final uid = _userId ?? await resolveLibraryUserId();
      _userId = uid;
      final created = await createUserBuild(
        db,
        uid,
        CreateBuildCommand(
          name: name,
          className: className,
          exoticArmorHash: exoticArmorHash,
          exoticArmorName: exoticArmorName,
          exoticWeaponHash: exoticWeaponHash,
          exoticWeaponName: exoticWeaponName,
          pinnedSuper: pinnedSuper,
          synergyTypes: [for (final d in types) d.toDomain()],
        ),
      );
      final builds = await listUserBuilds(db, uid);
      if (_disposed) return null;
      final epoch = ++_selectionEpoch;
      _builds = builds;
      _selected = created;
      _createDraftTypes = const [];
      await _syncComposeAfterBuildLoad(created, epoch: epoch);
      if (!_isCurrent(epoch)) return null;
      _error = null;
      notifyListeners();
      return null;
    } on UseCaseException catch (e) {
      _error = e.message;
      notifyListeners();
      return e.message;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return e.toString();
    }
  }

  // ---------------------------------------------------------------------------
  // Variants, attachments, slot pins
  // ---------------------------------------------------------------------------

  Future<void> selectVariant(String? variantId) async {
    if (_disposed) return;
    final epoch = ++_selectionEpoch;
    final sel = _selected;
    final uid = _userId;
    if (sel == null || uid == null || variantId == null) {
      _selectedVariant = null;
      _attachments = const [];
      _slotPins = const [];
      _coverage = null;
      _threeGate = null;
      notifyListeners();
      return;
    }
    VariantRecord? match;
    for (final v in sel.variants) {
      if (v.id == variantId) {
        match = v;
        break;
      }
    }
    _selectedVariant = match;
    if (match != null) {
      await _loadComposeForVariant(uid, sel.build.id, match.id, epoch: epoch);
    } else {
      _attachments = const [];
      _slotPins = const [];
      _coverage = null;
      _threeGate = null;
    }
    if (!_isCurrent(epoch)) return;
    notifyListeners();
  }

  /// Create a non-default named variant; selects it on success.
  Future<String?> createVariant({required String name}) async {
    final sel = _selected;
    final uid = _userId;
    if (sel == null || uid == null) {
      return 'No build selected';
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      const msg = 'Variant name cannot be empty';
      _error = msg;
      notifyListeners();
      return msg;
    }
    try {
      final created = await createUserVariant(
        db,
        uid,
        sel.build.id,
        CreateVariantCommand(name: trimmed),
      );
      if (created == null) {
        return 'Build not found';
      }
      final detail = await getBuildDetail(db, uid, sel.build.id);
      if (_disposed) return null;
      final epoch = ++_selectionEpoch;
      _selected = detail;
      if (detail != null) {
        await _syncComposeAfterBuildLoad(
          detail,
          preferredVariantId: created.id,
          epoch: epoch,
        );
      }
      if (!_isCurrent(epoch)) return null;
      _error = null;
      notifyListeners();
      return null;
    } on UseCaseException catch (e) {
      _error = e.message;
      notifyListeners();
      return e.message;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return e.toString();
    }
  }

  /// Attach a library set (live) to the selected variant.
  Future<String?> attachSet(
    String setId, {
    AttachmentMode mode = AttachmentMode.live,
  }) async {
    final sel = _selected;
    final variant = _selectedVariant;
    final uid = _userId;
    if (sel == null || variant == null || uid == null) {
      return 'No variant selected';
    }
    final id = setId.trim();
    if (id.isEmpty) {
      return 'Set id required';
    }
    if (_attachments.any((a) => a.record.setId == id)) {
      const msg = 'Set is already attached';
      _error = msg;
      notifyListeners();
      return msg;
    }

    final next = <SetAttachmentInput>[
      for (final a in _attachments)
        SetAttachmentInput(
          setId: a.record.setId,
          mode: parseAttachmentModeWire(a.record.mode),
          snapshotConfigs: a.record.snapshotConfigs,
        ),
      SetAttachmentInput(setId: id, mode: mode),
    ];

    return _replaceAttachments(sel.build.id, variant.id, next);
  }

  /// Detach a set from the selected variant.
  Future<String?> detachSet(String setId) async {
    final sel = _selected;
    final variant = _selectedVariant;
    final uid = _userId;
    if (sel == null || variant == null || uid == null) {
      return 'No variant selected';
    }
    final next = <SetAttachmentInput>[
      for (final a in _attachments)
        if (a.record.setId != setId)
          SetAttachmentInput(
            setId: a.record.setId,
            mode: parseAttachmentModeWire(a.record.mode),
            snapshotConfigs: a.record.snapshotConfigs,
          ),
    ];
    return _replaceAttachments(sel.build.id, variant.id, next);
  }

  /// Pin or clear instance on a live-attached set slot.
  Future<String?> pinSlot({
    required String setId,
    required String slot,
    String? instanceId,
    String? setItemId,
  }) async {
    final uid = _userId;
    final variant = _selectedVariant;
    if (uid == null || variant == null) {
      return 'No variant selected';
    }

    final att = _attachments.where((a) => a.record.setId == setId).toList();
    if (att.isEmpty) {
      return 'Set is not attached';
    }
    if (att.single.record.mode != AttachmentMode.live.wireName) {
      const msg = 'Pin edit requires live attachment (snapshot is display-only)';
      _error = msg;
      notifyListeners();
      return msg;
    }

    try {
      final detail = await getSetDetail(db, uid, setId);
      if (detail == null) {
        return 'Set not found';
      }
      final active = detail.activeItems;
      SetItemRecord? item;
      if (setItemId != null) {
        for (final i in active) {
          if (i.id == setItemId) {
            item = i;
            break;
          }
        }
      }
      item ??= () {
        for (final i in active) {
          if (i.slot == slot) return i;
        }
        return null;
      }();
      if (item == null) {
        return 'Slot item not found on set';
      }

      final pin = instanceId?.trim();
      final updated = await upsertUserSetItem(
        db,
        uid,
        setId,
        UpsertSetItemCommand(
          slot: item.slot,
          itemHash: item.itemHash,
          itemName: item.itemName,
          instanceId: (pin == null || pin.isEmpty) ? null : pin,
          selectedPerks: item.selectedPerks,
          masterworkHash: item.masterworkHash,
          modHashes: item.modHashes,
          sortOrder: item.sortOrder,
          replaceExisting: true,
        ),
      );
      if (updated == null) {
        return 'Set not found';
      }

      final sel = _selected;
      if (sel != null && !_disposed) {
        final epoch = ++_selectionEpoch;
        await _loadComposeForVariant(uid, sel.build.id, variant.id, epoch: epoch);
        if (!_isCurrent(epoch)) return null;
      }
      _error = null;
      notifyListeners();
      return null;
    } on UseCaseException catch (e) {
      _error = e.message;
      notifyListeners();
      return e.message;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return e.toString();
    }
  }

  Future<String?> _replaceAttachments(
    String buildId,
    String variantId,
    List<SetAttachmentInput> next,
  ) async {
    final uid = _userId;
    if (uid == null) return 'No user';
    final startEpoch = _selectionEpoch;
    try {
      await updateUserVariant(
        db,
        uid,
        buildId,
        variantId,
        UpdateVariantCommand(attachments: next),
      );
      if (!_isCurrent(startEpoch)) return null;
      final detail = await getBuildDetail(db, uid, buildId);
      if (!_isCurrent(startEpoch)) return null;
      _selected = detail;
      if (detail != null) {
        await _syncComposeAfterBuildLoad(
          detail,
          preferredVariantId: variantId,
          epoch: startEpoch,
        );
      }
      if (!_isCurrent(startEpoch)) return null;
      _error = null;
      notifyListeners();
      return null;
    } on UseCaseException catch (e) {
      if (_isCurrent(startEpoch)) {
        try {
          await _loadComposeForVariant(uid, buildId, variantId, epoch: startEpoch);
        } catch (_) {}
      }
      final msg = _isOccupancyCode(e.code)
          ? formatSetOccupancyUseCaseMessage(e)
          : formatComposeError(e.message);
      if (_isCurrent(startEpoch)) {
        _error = msg;
        notifyListeners();
      }
      return msg;
    } catch (e) {
      if (_isCurrent(startEpoch)) {
        try {
          await _loadComposeForVariant(uid, buildId, variantId, epoch: startEpoch);
        } catch (_) {}
        _error = e.toString();
        notifyListeners();
      }
      return e.toString();
    }
  }

  static bool _isOccupancyCode(UseCaseErrorCode code) {
    return code == UseCaseErrorCode.setMinItems ||
        code == UseCaseErrorCode.modSetMinSlots ||
        code == UseCaseErrorCode.pairIncomplete ||
        code == UseCaseErrorCode.setNotAttachable;
  }

  // ---------------------------------------------------------------------------
  // Soft coverage + soft stat targets (display only)
  // ---------------------------------------------------------------------------

  /// Re-query soft coverage without mutating kit.
  Future<void> refreshSoftCoverage() async {
    if (_disposed) return;
    final epoch = _selectionEpoch;
    final sel = _selected;
    final variant = _selectedVariant;
    final uid = _userId;
    if (sel == null || variant == null || uid == null) {
      _coverage = null;
      notifyListeners();
      return;
    }
    await _loadSoftCoverage(uid, sel.build.id, variant.id, epoch: epoch);
    if (!_isCurrent(epoch)) return;
    notifyListeners();
  }

  /// Explicit save of soft stat targets — never called from coverage.
  Future<String?> saveSoftStatTargets(SoftStatTargets targets) async {
    final sel = _selected;
    final uid = _userId;
    if (sel == null || uid == null) {
      return 'No build selected';
    }
    final startEpoch = _selectionEpoch;
    try {
      final normalized = normalizeSoftStatTargets(targets);
      final priorVariantId = _selectedVariant?.id;
      final updated = await updateUserBuild(
        db,
        uid,
        sel.build.id,
        UpdateBuildCommand(softStatTargets: normalized),
      );
      if (updated == null) {
        return 'Build not found';
      }
      if (!_isCurrent(startEpoch)) return null;
      _selected = updated;
      _softStatTargets = softStatTargetsFromJson(updated.build.softStatTargets);
      final builds = await listUserBuilds(db, uid);
      if (!_isCurrent(startEpoch)) return null;
      _builds = builds;
      await _syncComposeAfterBuildLoad(
        updated,
        preferredVariantId: priorVariantId,
        epoch: startEpoch,
      );
      if (!_isCurrent(startEpoch)) return null;
      _error = null;
      notifyListeners();
      return null;
    } on SoftStatTargetsException catch (e) {
      if (_isCurrent(startEpoch)) {
        _error = e.message;
        notifyListeners();
      }
      return e.message;
    } on UseCaseException catch (e) {
      if (_isCurrent(startEpoch)) {
        _error = e.message;
        notifyListeners();
      }
      return e.message;
    } catch (e) {
      if (_isCurrent(startEpoch)) {
        _error = e.toString();
        notifyListeners();
      }
      return e.toString();
    }
  }

  Future<String?> saveSoftStatTargetsFromFields(Map<String, String> fields) async {
    try {
      final targets = softStatTargetsFromFieldMap(fields);
      return saveSoftStatTargets(targets);
    } on FormatException catch (e) {
      final msg = e.message;
      _error = msg;
      notifyListeners();
      return msg;
    }
  }

  void _clearCompose() {
    _selectedVariant = null;
    _attachments = const [];
    _slotPins = const [];
    _attachableSets = const [];
    _coverage = null;
    _threeGate = null;
    _softStatTargets = const SoftStatTargets();
  }

  Future<void> _syncComposeAfterBuildLoad(
    BuildDetail detail, {
    String? preferredVariantId,
    required int epoch,
  }) async {
    if (!_isCurrent(epoch)) return;
    final uid = _userId;
    if (uid == null) {
      _clearCompose();
      return;
    }
    // BR-ATT-006: only packages that pass set-level floors are attachable.
    final allSets = await listUserSets(db, uid);
    if (!_isCurrent(epoch)) return;
    final attachable = <SetRecord>[];
    for (final s in allSets) {
      final type = SetType.tryParse(s.type);
      if (type == null) continue;
      final active = await listActiveSetItems(db, s.id);
      if (!_isCurrent(epoch)) return;
      if (setWouldPassSaveRules(
        type,
        occupancyItemsFromRecords(active),
      )) {
        attachable.add(s);
      }
    }
    if (!_isCurrent(epoch)) return;
    _attachableSets = attachable;

    VariantRecord? pick;
    if (preferredVariantId != null) {
      for (final v in detail.variants) {
        if (v.id == preferredVariantId) {
          pick = v;
          break;
        }
      }
    }
    if (pick == null && detail.variants.isNotEmpty) {
      VariantRecord? def;
      for (final v in detail.variants) {
        if (v.isDefault) {
          def = v;
          break;
        }
      }
      pick = def ?? detail.variants.first;
    }

    _softStatTargets = softStatTargetsFromJson(detail.build.softStatTargets);

    _selectedVariant = pick;
    if (pick != null) {
      await _loadComposeForVariant(uid, detail.build.id, pick.id, epoch: epoch);
    } else {
      _attachments = const [];
      _slotPins = const [];
      _coverage = null;
      _threeGate = null;
    }
  }

  Future<void> _loadComposeForVariant(
    int userId,
    String buildId,
    String variantId, {
    required int epoch,
  }) async {
    if (!_isCurrent(epoch)) return;
    final atts = await getVariantAttachments(db, variantId);
    if (!_isCurrent(epoch)) return;
    final views = <AttachmentView>[];
    for (final a in atts) {
      final set = await getSet(db, userId, a.setId);
      if (!_isCurrent(epoch)) return;
      views.add(
        AttachmentView(
          record: a,
          setName: set?.name,
          setType: set?.type,
        ),
      );
    }
    if (!_isCurrent(epoch)) return;
    _attachments = views;

    final expanded = await expandAttachmentsToItems(db, userId, atts);
    if (!_isCurrent(epoch)) return;
    final pins = <SlotPinView>[];
    for (final item in expanded) {
      String? setItemId;
      String mode = AttachmentMode.live.wireName;
      for (final a in atts) {
        if (a.setId == item.setId) {
          mode = a.mode;
          break;
        }
      }
      if (mode == AttachmentMode.live.wireName) {
        final active = await listActiveSetItems(db, item.setId);
        if (!_isCurrent(epoch)) return;
        for (final si in active) {
          if (si.slot == item.slot.wireName && si.itemHash == item.itemHash) {
            setItemId = si.id;
            break;
          }
        }
      }
      pins.add(
        SlotPinView(
          slot: item.slot.wireName,
          itemHash: item.itemHash,
          itemName: item.itemName,
          setId: item.setId,
          attachmentMode: mode,
          instanceId: item.instanceId,
          setItemId: setItemId,
        ),
      );
    }
    if (!_isCurrent(epoch)) return;
    pins.sort((a, b) => a.slot.compareTo(b.slot));
    _slotPins = pins;

    final sel = _selected;
    if (sel != null) {
      for (final v in sel.variants) {
        if (v.id == variantId) {
          _selectedVariant = v;
          break;
        }
      }
      _softStatTargets = softStatTargetsFromJson(sel.build.softStatTargets);
    }

    // Soft coverage: display only — does not mutate attachments/pins/targets.
    await _loadSoftCoverage(userId, buildId, variantId, epoch: epoch);
    if (!_isCurrent(epoch)) return;
    await _loadThreeGate(userId, buildId, variantId, epoch: epoch);
  }

  Future<void> _loadSoftCoverage(
    int userId,
    String buildId,
    String variantId, {
    required int epoch,
  }) async {
    try {
      final indexes = loadCoverageIndexes(
        weaponElementByHash: coverageWeaponElementByHash,
        setBonusByItemHash: coverageSetBonusByItemHash,
      );
      final result = await queryVariantCoverage(
        db,
        userId,
        buildId,
        variantId,
        indexes: indexes,
        statEstimate: softStatEstimateOverride,
      );
      if (!_isCurrent(epoch)) return;
      _coverage = result;
    } catch (_) {
      if (!_isCurrent(epoch)) return;
      _coverage = null;
    }
  }

  Future<void> _loadThreeGate(
    int userId,
    String buildId,
    String variantId, {
    required int epoch,
  }) async {
    try {
      final build = await getBuild(db, userId, buildId);
      final variant = await getVariant(db, buildId, variantId);
      if (!_isCurrent(epoch)) return;
      if (build == null || variant == null) {
        _threeGate = null;
        return;
      }
      final resolved = await resolveUserVariant(db, userId, buildId, variantId);
      if (!_isCurrent(epoch)) return;
      if (resolved == null) {
        _threeGate = null;
        return;
      }
      // Gate-1 kit bar: effective kit for the **active** variant only.
      final kit = loadEffectiveSubclassKit(
        buildSubclass: build.subclass,
        variantSubclassKit: variant.subclassKit,
        pinnedSuper: build.pinnedSuper,
      );
      final aspects = kit.aspects
          .map((a) => a.trim())
          .where((a) => a.isNotEmpty)
          .toList();
      // Capacity unknown without entity ports — soft path (capacityResolved false).
      final designated = await loadDesignatedSynergies(
        db,
        userId,
        build.synergyTypes,
      );
      final invRows = await listInventoryItems(db, userId);
      final inventory = buildInventoryPinIndex([
        for (final row in invRows)
          InventoryPinItem(instanceId: row.instanceId, itemHash: row.itemHash),
      ]);
      final hasMods = await variantHasMods(
        db,
        userId,
        await listAttachments(db, variantId),
      );
      if (!_isCurrent(epoch)) return;
      _threeGate = evaluateThreeGateReadiness(
        resolved: resolved,
        isDefault: variant.isDefault,
        className: build.className,
        subclassKit: kit,
        hasMods: hasMods,
        fragmentCapacity: 0,
        capacityResolved: aspects.isEmpty,
        artifactHash: variant.artifactHash,
        artifactConfig: variant.artifactConfig,
        designatedSynergies: designated,
        inventory: inventory,
        matchCtx: MatchEvidenceContext(
          setBonusByItemHash: coverageSetBonusByItemHash,
        ),
      );
    } catch (_) {
      if (!_isCurrent(epoch)) return;
      _threeGate = null;
    }
  }
}
