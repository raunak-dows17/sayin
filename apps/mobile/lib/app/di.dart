import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/health/data/rawly_system_repository.dart';
import 'package:sayin/features/health/domain/system_repository.dart';
import 'package:sayin/features/health/presentation/home_store.dart';

/// Builds the root dependency graph.
///
/// Features depend on domain interfaces; raw_lib lives only in the data layer.
RawScope createAppScope() {
  return RawScope.root()
    ..putLazy<SystemRepository>((_) => RawlySystemRepository(), dispose: false)
    ..putLazy<HomeStore>((scope) => HomeStore(scope.read<SystemRepository>()));
}
