import 'package:flutter/material.dart';

import '../../core/update/update_check_gate.dart';
import '../../features/workbench/presentation/workbench_page.dart';

class WorkbenchShell extends StatelessWidget {
  const WorkbenchShell({
    super.key,
    this.onOpenExam,
    this.showUpdateChecks = true,
  });

  final Future<void> Function()? onOpenExam;
  final bool showUpdateChecks;

  @override
  Widget build(BuildContext context) {
    final workbench = WorkbenchPage(onOpenExam: onOpenExam);
    return showUpdateChecks ? UpdateCheckGate(child: workbench) : workbench;
  }
}
