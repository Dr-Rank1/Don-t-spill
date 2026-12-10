/// Native `dart:io` memory usage reader reporting current process RSS in MiB.
library;

import 'dart:io';

/// Returns current resident set size (RSS) in MiB via [ProcessInfo.currentRss].
double? readCurrentRssMb() => ProcessInfo.currentRss / (1024.0 * 1024.0);
