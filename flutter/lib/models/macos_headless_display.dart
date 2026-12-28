const macOSHeadlessDisplayKey = 'macos_headless_display';

class MacOSHeadlessDisplay {
  final bool available;
  final bool enabled;
  final bool active;
  final bool headless;

  const MacOSHeadlessDisplay(
      {this.available = false,
      this.enabled = false,
      this.active = false,
      this.headless = false});

  factory MacOSHeadlessDisplay.parse(dynamic value) {
    if (value is! Map) return const MacOSHeadlessDisplay();
    return MacOSHeadlessDisplay(
        available: value['available'] == true,
        enabled: value['enabled'] == true,
        active: value['active'] == true,
        headless: value['headless'] == true);
  }

  bool get canToggle => available && (headless || active || enabled);
}
