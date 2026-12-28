import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/macos_headless_display.dart';

void main() {
  test('old or malformed peers cannot expose a nonfunctional virtual display',
      () {
    for (final value in [
      null,
      true,
      'yes',
      [],
      {},
      {'available': 'true'}
    ]) {
      expect(MacOSHeadlessDisplay.parse(value).canToggle, isFalse);
    }
  });
  test(
      'headless creation and owned removal are allowed without altering other screens',
      () {
    expect(
        MacOSHeadlessDisplay.parse({'available': true, 'headless': true})
            .canToggle,
        isTrue);
    expect(
        MacOSHeadlessDisplay.parse(
            {'available': true, 'active': true, 'enabled': true}).canToggle,
        isTrue);
    expect(
        MacOSHeadlessDisplay.parse({'available': true, 'headless': false})
            .canToggle,
        isFalse);
    expect(
        MacOSHeadlessDisplay.parse({'available': false, 'headless': true})
            .canToggle,
        isFalse);
  });
}
