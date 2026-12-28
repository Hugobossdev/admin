class AdminReportPeriod {
  const AdminReportPeriod({
    required this.from,
    required this.to,
    required this.timeZone,
    required this.label,
  });
  final String from;
  final String to;
  final String timeZone;
  final String label;

  static AdminReportPeriod? parse(dynamic value) {
    if (value is! Map) return null;
    final from = value['from'];
    final to = value['to'];
    final zone = value['timeZone'];
    final label = value['label'];
    if (from is! String ||
        to is! String ||
        zone is! String ||
        label is! String ||
        zone.isEmpty ||
        label.isEmpty ||
        DateTime.tryParse(from) == null ||
        DateTime.tryParse(to) == null ||
        DateTime.parse(from).isAfter(DateTime.parse(to))) {
      return null;
    }
    return AdminReportPeriod(from: from, to: to, timeZone: zone, label: label);
  }
}

/// Session memory for date choices. No tokens or report data are persisted.
class AdminReportSelection {
  AdminReportSelection(this.preset);
  String preset;
  bool custom = false;
  String? from;
  String? to;
  AdminReportPeriod? resolved;
  int revision = 0;

  /// A preset is resolved again by the server at each read: its last known
  /// bounds would hide everything that happened since.
  Map<String, String> get query => custom
      ? {'from': ?from, 'to': ?to}
      : {'range': preset};

  void choosePreset(String value) {
    if (!const [
      'today',
      'yesterday',
      '7d',
      '30d',
      'month',
      '90d',
    ].contains(value)) {
      throw ArgumentError.value(value);
    }
    preset = value;
    custom = false;
    from = null;
    to = null;
    resolved = null;
    revision++;
  }

  void chooseBounds({String? from, String? to}) {
    custom = true;
    this.from = from;
    this.to = to;
    resolved = null;
    revision++;
  }

  void accept(AdminReportPeriod period) {
    from = period.from;
    to = period.to;
    resolved = period;
  }
}
