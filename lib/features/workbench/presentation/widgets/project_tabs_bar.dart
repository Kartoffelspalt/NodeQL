import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import '../../../../core/theme/theme_controller.dart';
import '../../../../localization/translation_catalog.dart';
import '../engine/open_projects.dart';

class ProjectTabsBar extends StatefulWidget {
  const ProjectTabsBar({
    super.key,
    required this.projects,
    required this.activeProjectId,
    required this.catalog,
    required this.enabled,
    required this.onSelect,
    required this.onClose,
    required this.onOpen,
    required this.onNew,
  });

  final List<OpenProject> projects;
  final String activeProjectId;
  final TranslationCatalog catalog;
  final bool enabled;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onClose;
  final VoidCallback onOpen;
  final VoidCallback onNew;

  @override
  State<ProjectTabsBar> createState() => _ProjectTabsBarState();
}

class _ProjectTabsBarState extends State<ProjectTabsBar> {
  final _activeTabKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _revealActiveTab();
  }

  @override
  void didUpdateWidget(covariant ProjectTabsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeProjectId != oldWidget.activeProjectId ||
        widget.projects.length != oldWidget.projects.length) {
      _revealActiveTab();
    }
  }

  void _revealActiveTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tabContext = _activeTabKey.currentContext;
      final tab = tabContext?.findRenderObject();
      if (tabContext == null || tab == null) return;
      final scroll = Scrollable.of(tabContext).position;
      final viewport = RenderAbstractViewport.of(tab);
      final start = viewport.getOffsetToReveal(tab, 0).offset;
      final end = viewport.getOffsetToReveal(tab, 1).offset;
      final offset = scroll.pixels
          .clamp(math.min(start, end), start)
          .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
          .toDouble();
      if (offset != scroll.pixels) scroll.jumpTo(offset);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final style = NodeQlSurfaceStyle.of(context);
    final divider = style.borderSide(colors.border);
    return Material(
      color: colors.panel,
      child: SizedBox(
        height: 40,
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: divider)),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 0),
                  child: Row(
                    spacing: 4,
                    children: [
                      for (final project in widget.projects)
                        _ProjectTab(
                          key: project.id == widget.activeProjectId
                              ? _activeTabKey
                              : ValueKey(project.id),
                          project: project,
                          selected: project.id == widget.activeProjectId,
                          enabled: widget.enabled,
                          closeLabel: widget.catalog.text('project.closeTab', {
                            'name': project.name,
                          }),
                          unsavedLabel: widget.catalog.text('project.unsaved'),
                          onSelect: () => widget.onSelect(project.id),
                          onClose: () => widget.onClose(project.id),
                        ),
                    ],
                  ),
                ),
              ),
              Container(width: divider.width, height: 18, color: divider.color),
              const SizedBox(width: 6),
              IconButton(
                key: const ValueKey('new-project'),
                tooltip: widget.catalog.text('project.new.title'),
                onPressed: widget.enabled ? widget.onNew : null,
                style: _iconButtonStyle(context, size: 30, color: colors.muted),
                icon: const Icon(Icons.add_rounded, size: 18),
              ),
              IconButton(
                key: const ValueKey('open-projects'),
                tooltip: widget.catalog.text('project.openDialog'),
                onPressed: widget.enabled ? widget.onOpen : null,
                style: _iconButtonStyle(context, size: 30, color: colors.muted),
                icon: const Icon(Icons.folder_open_outlined, size: 18),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectTab extends StatelessWidget {
  const _ProjectTab({
    super.key,
    required this.project,
    required this.selected,
    required this.enabled,
    required this.closeLabel,
    required this.unsavedLabel,
    required this.onSelect,
    required this.onClose,
  });

  final OpenProject project;
  final bool selected;
  final bool enabled;
  final String closeLabel;
  final String unsavedLabel;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final style = NodeQlSurfaceStyle.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final foreground = selected ? colors.topBarForeground : colors.muted;
    final iconColor = selected ? accent : colors.muted;
    final radius = BorderRadius.vertical(
      top: Radius.circular(style.radiusSmall),
    );
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? colors.panelElevated : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: selected ? style.borderSide(colors.border) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 34,
          child: Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: project.path ?? project.name,
                    excludeFromSemantics: true,
                    child: InkWell(
                      key: ValueKey('project-tab-${project.id}'),
                      onTap: enabled ? onSelect : null,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: 11,
                          end: 7,
                        ),
                        child: SizedBox(
                          height: 34,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                selected
                                    ? Icons.folder_rounded
                                    : Icons.folder_outlined,
                                color: iconColor,
                                size: 16,
                              ),
                              const SizedBox(width: 7),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 168,
                                ),
                                child: Text(
                                  project.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        color: foreground,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                ),
                              ),
                              if (project.isDirty)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 6,
                                  ),
                                  child: Icon(
                                    Icons.circle,
                                    key: ValueKey(
                                      'dirty-project-${project.id}',
                                    ),
                                    size: 8,
                                    color: accent,
                                    semanticLabel: unsavedLabel,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey('close-project-${project.id}'),
                    tooltip: closeLabel,
                    onPressed: enabled ? onClose : null,
                    style: _iconButtonStyle(
                      context,
                      size: 26,
                      color: colors.muted,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 14),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              if (selected)
                PositionedDirectional(
                  start: 10,
                  end: 10,
                  bottom: 1,
                  child: IgnorePointer(
                    child: SizedBox(
                      height: 2,
                      child: ColoredBox(color: accent),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

ButtonStyle _iconButtonStyle(
  BuildContext context, {
  required double size,
  required Color color,
}) => IconButton.styleFrom(
  foregroundColor: color,
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  fixedSize: Size.square(size),
  minimumSize: Size.square(size),
  padding: EdgeInsets.zero,
  shape: RoundedRectangleBorder(
    borderRadius: NodeQlSurfaceStyle.of(context).smallBorderRadius,
  ),
);
