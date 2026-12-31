import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/ios_container.dart';

const _old = '/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555';
const _new = '/var/mobile/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE';

void main() {
  tearDown(() => IosContainer.init(''));

  test('folder app pindah: semua alamat di JSON menunjuk folder yang sekarang', () {
    IosContainer.init('$_new/Documents');
    expect(
        IosContainer.relocate('{"Foto":[{"localPath":"$_old/Documents/photos/a.jpg"},'
            '{"localPath":"$_old/Documents/photos/b.jpg"}],"Plot":"A1"}'),
        '{"Foto":[{"localPath":"$_new/Documents/photos/a.jpg"},'
        '{"localPath":"$_new/Documents/photos/b.jpg"}],"Plot":"A1"}');
  });

  test('Android dan alamat lain tidak diubah', () {
    const android = '/data/user/0/io.github.sandirizqi.terestria/app_flutter/photos/a.jpg';
    IosContainer.init('/data/user/0/io.github.sandirizqi.terestria/app_flutter');
    expect(IosContainer.relocate(android), android);
    expect(IosContainer.relocate(_old), _old);
    IosContainer.init('$_new/Documents');
    expect(IosContainer.relocate(android), android);
    expect(IosContainer.relocate('https://contoh.id/a.jpg'), 'https://contoh.id/a.jpg');
  });
}
