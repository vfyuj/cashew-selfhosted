import 'package:cashew_selfhosted/widgets/account/adminUsersSection.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class ManageUsersPage extends StatelessWidget {
  const ManageUsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "manage-users".tr(),
      horizontalPaddingConstrained: true,
      dragDownToDismiss: true,
      slivers: [
        SliverToBoxAdapter(child: const AdminUsersSection()),
      ],
    );
  }
}
