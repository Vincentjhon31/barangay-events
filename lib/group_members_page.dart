import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'add_event_page.dart' show EventColorSwatch;
import 'avatar_image.dart';
import 'event_colors.dart';
import 'event_store.dart';
import 'group_qr.dart';
import 'l10n/app_localizations.dart';
import 'liquid_glass_components.dart';

/// A group's member roster: search, and — for admins — promote to admin or
/// remove a member. Also surfaces the invite code and its QR (to show or
/// share), since there's no live user directory to "add" someone from
/// directly.
class GroupMembersPage extends StatefulWidget {
  const GroupMembersPage({
    super.key,
    required this.group,
    required this.eventRepository,
    required this.currentUserId,
    this.canManageGroups = false,
  });

  final BarangayGroup group;
  final EventRepository eventRepository;
  final String? currentUserId;

  /// Holders of the "Manage groups" admin permission (admins it's left on
  /// for, and the superadmin): can toggle the verified/official badge, and
  /// use ownership transfer as a fallback for a group whose creator
  /// already left/was demoted.
  final bool canManageGroups;

  @override
  State<GroupMembersPage> createState() => _GroupMembersPageState();
}

class _GroupMembersPageState extends State<GroupMembersPage> {
  final _searchController = TextEditingController();
  List<GroupMember> _members = const [];
  String _query = '';
  bool _loading = true;
  final Set<String> _busyIds = {};

  // Tracked locally (rather than read straight off widget.group) since
  // both can change while this page is open — a toggle or a completed
  // transfer needs to be reflected immediately, not just after re-opening.
  late bool _isVerified = widget.group.isVerified;
  late String? _createdBy = widget.group.createdBy;
  late bool _requiresApproval = widget.group.requiresApproval;
  late String _name = widget.group.name;
  late String? _colorKey = widget.group.colorKey;
  bool _verifyBusy = false;
  bool _transferBusy = false;
  bool _joinPolicyBusy = false;
  bool _renameBusy = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final members = await widget.eventRepository.listGroupMembers(widget.group.id);
      if (!mounted) return;
      setState(() => _members = members);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotLoadMembersError)),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _myRole {
    for (final member in _members) {
      if (member.userId == widget.currentUserId) return member.role;
    }
    return '';
  }

  bool get _isAdmin => _myRole == 'admin';

  bool get _isCreator => _createdBy != null && _createdBy == widget.currentUserId;

  /// Ownership transfer is offered to the current creator, or to a
  /// "Manage groups" admin as a fallback for a group whose creator already
  /// left/was demoted and can't do this themselves.
  bool get _canTransferOwnership => _isCreator || widget.canManageGroups;

  List<GroupMember> get _filtered {
    final needle = _query.trim().toLowerCase();
    if (needle.isEmpty) return _members;
    return _members.where((member) => member.displayName.toLowerCase().contains(needle)).toList();
  }

  Future<void> _promote(GroupMember member) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busyIds.add(member.userId));
    try {
      await widget.eventRepository.promoteMember(widget.group.id, member.userId);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.promotedToAdminMessage(member.displayName))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotPromoteError)),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(member.userId));
    }
  }

  Future<void> _remove(GroupMember member) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.removeMemberTitle(member.displayName)),
        content: Text(l10n.removeMemberBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.removeButton),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busyIds.add(member.userId));
    try {
      await widget.eventRepository.removeMember(widget.group.id, member.userId);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.removedMemberMessage(member.displayName))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotRemoveError)),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(member.userId));
    }
  }

  Future<void> _toggleVerified() async {
    final l10n = AppLocalizations.of(context)!;
    final next = !_isVerified;
    setState(() => _verifyBusy = true);
    try {
      await widget.eventRepository.setGroupVerified(widget.group.id, next);
      if (!mounted) return;
      setState(() => _isVerified = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(next ? l10n.verifiedGroupMarked : l10n.verifiedGroupUnmarked)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotUpdateGroupError)),
      );
    } finally {
      if (mounted) setState(() => _verifyBusy = false);
    }
  }

  Future<void> _toggleRequiresApproval() async {
    final l10n = AppLocalizations.of(context)!;
    final next = !_requiresApproval;
    setState(() => _joinPolicyBusy = true);
    try {
      await widget.eventRepository.setGroupRequiresApproval(widget.group.id, next);
      if (!mounted) return;
      setState(() => _requiresApproval = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(next ? l10n.requireApprovalEnabledMessage : l10n.requireApprovalDisabledMessage),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotUpdateJoinSettingError)),
      );
    } finally {
      if (mounted) setState(() => _joinPolicyBusy = false);
    }
  }

  Future<void> _rename() async {
    final l10n = AppLocalizations.of(context)!;
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameGroupDialog(initialName: _name),
    );
    if (newName == null || !mounted) return;

    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.enterGroupNameError)),
      );
      return;
    }
    if (trimmed == _name) return;

    setState(() => _renameBusy = true);
    try {
      await widget.eventRepository.renameGroup(widget.group.id, trimmed);
      if (!mounted) return;
      setState(() => _name = trimmed);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.groupRenamedMessage(trimmed))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotRenameGroupError)),
      );
    } finally {
      if (mounted) setState(() => _renameBusy = false);
    }
  }

  Future<void> _setColor(String colorKey) async {
    final l10n = AppLocalizations.of(context)!;
    final previous = _colorKey;
    setState(() => _colorKey = colorKey);
    try {
      await widget.eventRepository.setGroupColor(widget.group.id, colorKey);
    } catch (_) {
      if (!mounted) return;
      setState(() => _colorKey = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotUpdateGroupError)),
      );
    }
  }

  Future<void> _transferOwnership() async {
    final l10n = AppLocalizations.of(context)!;
    final candidates = _members.where((member) => member.userId != _createdBy).toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.noOtherMembersError)),
      );
      return;
    }

    final chosen = await showDialog<GroupMember>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.transferOwnershipToTitle),
        children: [
          for (final member in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(member),
              child: Text(member.displayName),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.makeOwnerTitle(chosen.displayName)),
        content: Text(l10n.makeOwnerBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.transferButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _transferBusy = true);
    try {
      await widget.eventRepository.transferGroupOwnership(widget.group.id, chosen.userId);
      await _load();
      if (!mounted) return;
      setState(() => _createdBy = chosen.userId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.ownershipTransferredMessage(chosen.displayName))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotTransferError)),
      );
    } finally {
      if (mounted) setState(() => _transferBusy = false);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.deleteGroupConfirmTitle(_name)),
        content: Text(l10n.deleteGroupConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.deleteGroupButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await widget.eventRepository.deleteGroup(widget.group.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotDeleteGroupError)),
      );
    }
  }

  bool _sharingQr = false;

  /// Shares the group's invite card (QR + name + code) as a PNG, with the
  /// code in the message too for anyone who can't scan.
  Future<void> _shareQr() async {
    final l10n = AppLocalizations.of(context)!;
    final group = widget.group;
    setState(() => _sharingQr = true);
    try {
      final png = await renderGroupQrCard(
        groupName: group.name,
        code: group.code,
        instructions: l10n.groupQrCardInstructions,
      );
      final fileName = 'group-qr-${group.code.toLowerCase()}.png';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: fileName)],
          fileNameOverrides: [fileName],
          text: l10n.shareGroupQrText(group.name, group.code),
          subject: group.name,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.couldNotShareQrError)),
      );
    } finally {
      if (mounted) setState(() => _sharingQr = false);
    }
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.group.code));
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.codeCopiedMessage(widget.group.code))),
    );
  }

  /// Verified badge + its "Manage groups" toggle, and the ownership-transfer
  /// entry point — only rendered when at least one of those is relevant
  /// to the viewer, so a regular member sees nothing extra here.
  Widget? _buildOwnerPanel() {
    if (!_isVerified && !widget.canManageGroups && !_canTransferOwnership && !_isCreator) return null;
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isVerified || widget.canManageGroups)
              Row(
                children: [
                  FaIcon(FontAwesomeIcons.certificate,
                      size: 16, color: _isVerified ? const Color(0xFF1F9D65) : colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isVerified ? l10n.verifiedOfficialGroup : l10n.notVerified,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: _isVerified ? const Color(0xFF1F9D65) : colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  if (widget.canManageGroups)
                    _verifyBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : TextButton(
                            onPressed: () => unawaited(_toggleVerified()),
                            child: Text(_isVerified ? l10n.removeMarkButton : l10n.markAsOfficialButton),
                          ),
                ],
              ),
            if (_canTransferOwnership) ...[
              if (_isVerified || widget.canManageGroups) const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.staffTurnoverHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _transferBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => unawaited(_transferOwnership()),
                          child: Text(l10n.transferOwnershipButton),
                        ),
                ],
              ),
            ],
            if (_isCreator) ...[
              if (_isVerified || widget.canManageGroups || _canTransferOwnership) const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.deleteGroupHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                          onPressed: () => unawaited(_delete()),
                          child: Text(l10n.deleteGroupButton),
                        ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Rename + join-policy toggle (open vs. requires approval) — visible
  /// to any admin of the group, independent of the owner-only settings
  /// above, since these are ordinary group settings rather than a trust
  /// signal. The buttons are Flexible so a long label (e.g. in Filipino)
  /// wraps instead of overflowing on a narrow phone.
  Widget? _buildGroupSettingsPanel() {
    if (!_isAdmin) return null;
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                FaIcon(FontAwesomeIcons.penToSquare, size: 16, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _name,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        l10n.renameGroupHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _renameBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Flexible(
                        child: TextButton(
                          onPressed: () => unawaited(_rename()),
                          child: Text(l10n.renameGroupButton),
                        ),
                      ),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                FaIcon(FontAwesomeIcons.palette, size: 16, color: groupColor(widget.group.id, _colorKey)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.eventColorLabel,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final key in eventColorPalette.keys)
                  EventColorSwatch(
                    key: Key('group-color-$key'),
                    colorKey: key,
                    // Also marks the default color while none has been picked.
                    selected: eventColorPalette[key] == groupColor(widget.group.id, _colorKey),
                    onTap: () => unawaited(_setColor(key)),
                  ),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                FaIcon(
                  _requiresApproval ? FontAwesomeIcons.userClock : FontAwesomeIcons.doorOpen,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _requiresApproval ? l10n.joinPolicyApprovalRequired : l10n.joinPolicyOpen,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        l10n.requiresApprovalHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _joinPolicyBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Flexible(
                        child: TextButton(
                          onPressed: () => unawaited(_toggleRequiresApproval()),
                          child: Text(_requiresApproval ? l10n.allowInstantJoinButton : l10n.requireApprovalButton),
                        ),
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar(GroupMember member) {
    final colorScheme = Theme.of(context).colorScheme;
    final avatarUrl = member.avatarUrl;
    return RoleAvatarFrame(
      role: member.accountRole,
      size: 40,
      child: avatarUrl != null && avatarUrl.isNotEmpty
          ? avatarImage(avatarUrl)
          : IconBadge(
              icon: FontAwesomeIcons.circleUser,
              tint: colorScheme.primary,
              size: 40,
              iconSize: 16,
            ),
    );
  }

  Widget _buildMemberRow(GroupMember member) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final busy = _busyIds.contains(member.userId);
    final isSelf = member.userId == widget.currentUserId;
    final canRemove = _isAdmin && !isSelf && (!member.isAdmin || _isCreator);
    final canPromote = _isAdmin && !member.isAdmin;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _buildAvatar(member),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isSelf ? l10n.memberYouSuffix(member.displayName) : member.displayName,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (member.isAdmin) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          l10n.adminBadge,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  l10n.joinedDatePrefix(DateFormat.yMMMd().format(member.joinedAt)),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (canPromote || canRemove)
            PopupMenuButton<String>(
              icon: FaIcon(FontAwesomeIcons.ellipsisVertical, size: 16, color: colorScheme.onSurfaceVariant),
              onSelected: (value) {
                if (value == 'promote') unawaited(_promote(member));
                if (value == 'remove') unawaited(_remove(member));
              },
              itemBuilder: (context) => [
                if (canPromote)
                  PopupMenuItem(value: 'promote', child: Text(l10n.promoteToAdminMenuItem)),
                if (canRemove)
                  PopupMenuItem(value: 'remove', child: Text(l10n.removeFromGroupMenuItem)),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    final ownerPanel = _buildOwnerPanel();
    final groupSettingsPanel = _buildGroupSettingsPanel();

    return GlassSubPage(
      title: _name,
      subtitle: '${_members.length} member${_members.length == 1 ? '' : 's'}'
          '${widget.group.isPrivate ? ' • Private' : ''}',
      children: [
        if (ownerPanel != null) ownerPanel,
        if (groupSettingsPanel != null) groupSettingsPanel,
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const IconBadge(
                    icon: FontAwesomeIcons.key,
                    tint: Color(0xFFFFA726),
                    size: 36,
                    iconSize: 14,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.invitePeopleTitle,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                l10n.invitePeopleBody(
                  widget.group.isPrivate ? l10n.sendsJoinRequestAction : l10n.joinsInstantlyAction,
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: colorScheme.onSurface.withValues(alpha: 0.06),
                      ),
                      child: Text(
                        widget.group.code,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: l10n.copyCodeTooltip,
                    onPressed: () => unawaited(_copyCode()),
                    icon: const FaIcon(FontAwesomeIcons.copy, size: 15),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  key: const Key('group-invite-qr'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    // Always white: dark modules on a light field is what
                    // every scanner expects, even in dark mode.
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: QrImageView(
                    data: groupQrPayload(widget.group.code),
                    size: 176,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF1B2733)),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF1B2733),
                    ),
                    semanticsLabel: l10n.scanQrTitle,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('group-share-qr'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: _sharingQr ? null : () => unawaited(_shareQr()),
                icon: const FaIcon(FontAwesomeIcons.shareNodes, size: 14),
                label: Text(l10n.shareQrButton),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            labelText: l10n.searchMembersLabel,
            hintText: l10n.searchMembersHint,
            prefixIcon: glassFieldIcon(FontAwesomeIcons.magnifyingGlass, size: 14),
            prefixIconConstraints: glassFieldIconConstraints,
          ),
        ),
        const SizedBox(height: 12),
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: FontAwesomeIcons.peopleGroup,
                    tint: colorScheme.primary,
                    size: 40,
                    iconSize: 16,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.membersHeader,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (_filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _query.isEmpty ? l10n.noMembersYet : l10n.noMembersMatch(_query),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              else
                for (final member in _filtered) _buildMemberRow(member),
            ],
          ),
        ),
      ],
    );
  }
}

/// Owns its own [TextEditingController] so it's disposed with the dialog
/// route, not while the dialog's close animation is still using it.
class _RenameGroupDialog extends StatefulWidget {
  const _RenameGroupDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.renameGroupTitle),
      content: TextField(
        key: const Key('rename-group-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: l10n.groupNameLabel),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
