/// Web/stub memory usage reader returning `null` when `dart:io` is absent.
library;

/// Returns process resident set size (RSS) in MiB when supported by host OS.
double? readCurrentRssMb() => null;
