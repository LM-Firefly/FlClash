import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../tool/src/package/context.dart';
import '../../tool/src/package/linux.dart';

PackageContext _context([ReleaseArch arch = ReleaseArch.amd64]) {
  return PackageContext(
    root: Directory.current.path,
    os: ReleaseOs.linux,
    arch: arch,
    version: '0.9.4-pre.2',
    channel: 'pre',
    commit: '394f5bb82a524db3838aa441a8a348d038666ad7',
    installedVersion: '0.9.4+2026111612',
    description: 'A proxy client.',
    outputDirectory: 'dist',
  );
}

void main() {
  test('passes appimagetool the architecture under its own name', () {
    expect(appImageArch(_context(ReleaseArch.arm64)), 'arm_aarch64');
    expect(appImageArch(_context()), 'x86_64');
  });

  test('points absolute RUNPATH entries at the library directory', () {
    expect(
      sanitizeRpath(r'/home/runner/lib:$ORIGIN/x:/usr/lib'),
      r'$ORIGIN:$ORIGIN/x',
    );
    expect(sanitizeRpath(r'$ORIGIN'), r'$ORIGIN');
    expect(sanitizeRpath(' .::\$ORIGIN/x\n'), r'$ORIGIN/x');
  });

  test(
    'the AppImage leaves the C++ runtime and graphics stack to the host',
    () {
      const ldd = '''
	linux-vdso.so.1 (0x0000ffff)
	libkeybinder-3.0.so.0 => /lib/aarch64-linux-gnu/libkeybinder-3.0.so.0 (0x1)
	libstdc++.so.6 => /lib/aarch64-linux-gnu/libstdc++.so.6 (0x2)
	libEGL.so.1 => /lib/aarch64-linux-gnu/libEGL.so.1 (0x3)
	/lib/ld-linux-aarch64.so.1 (0x4)
''';

      expect(bundledLibraries(ldd), {
        '/lib/aarch64-linux-gnu/libkeybinder-3.0.so.0',
      });
    },
  );

  test('the AppImage passes launch arguments on and keeps LD_LIBRARY_PATH', () {
    final appRun = appImageAppRun('FlClash');

    expect(appRun, contains('exec ./FlClash "\$@"'));
    expect(
      appRun,
      contains(
        'export LD_LIBRARY_PATH="\$PWD/usr/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"',
      ),
    );
  });

  test('the AppImage is the command line where it is called by its name', () {
    final image = Directory.systemTemp.createTempSync('app_run');
    addTearDown(() => image.deleteSync(recursive: true));
    for (final name in ['AppRun', 'FlClash', 'bin/flc']) {
      File(p.join(image.path, name))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          name == 'AppRun'
              ? appImageAppRun('FlClash')
              : '#!/bin/sh\necho "$name \$*"\n',
        );
    }
    Process.runSync('chmod', ['-R', '+x', image.path]);
    String ran(Map<String, String> environment) => Process.runSync(
      p.join(image.path, 'AppRun'),
      ['status'],
      environment: environment,
    ).stdout.toString();

    expect(ran({'ARGV0': '/home/user/.local/bin/flc'}), 'bin/flc status\n');
    expect(ran({'ARGV0': './FlClash.AppImage'}), 'FlClash status\n');
    expect(ran({}), 'FlClash status\n');
  }, testOn: '!windows');

  test('deb and rpm own the link to the command line', () {
    final context = _context();
    final spec = rpmSpec(context, context.makeConfig('rpm'));

    expect(debLinks(context), {'usr/bin/flc': '/opt/FlClash/bin/flc'});
    expect(
      spec,
      allOf(
        contains(
          '\nln -s %{_datadir}/%{name}/bin/flc %{buildroot}%{_bindir}/flc\n',
        ),
        contains('\n%files\n%{_bindir}/%{name}\n%{_bindir}/flc\n'),
      ),
    );
  });

  test('the rpm spec keeps the Core bytes and names the arch', () {
    final context = _context(ReleaseArch.arm64);
    final spec = rpmSpec(context, context.makeConfig('rpm'));

    expect(
      spec,
      startsWith(
        '%global debug_package %{nil}\n%global __os_install_post %{nil}\n\n',
      ),
    );
    expect(spec, contains('\nRelease: 2026111612%{?dist}\n'));
    expect(spec, contains('\nBuildArch: aarch64'));
    expect(spec, contains('\n%postun\nupdate-mime-database'));
    expect(spec, contains('%attr(0644, root, root) %{_datadir}/pixmaps/'));
  });

  test('the rpm install reads the staged tree by absolute macro', () {
    final context = _context();
    final spec = rpmSpec(context, context.makeConfig('rpm'));

    expect(spec, contains('cp -r %{_topdir}/BUILD/FlClash/* '));
    expect(spec, isNot(contains('cp -r FlClash/')));
  });

  test('the deb postrm removes the launcher link even when it is gone', () {
    final context = _context();
    final binary = context.linuxBinaryName;
    final files = debFiles(context, context.makeConfig('deb'));

    expect(
      files['DEBIAN/postinst'],
      contains('\nln -s /opt/$binary/$binary /usr/bin/$binary\n'),
    );
    final postrm = files['DEBIAN/postrm']!;
    expect(postrm, contains('\nrm -f /usr/bin/$binary\n'));
    expect(postrm, isNot(contains('\nrm /usr/bin/')));
    expect(postrm, endsWith('\nexit 0'));
  });

  test('desktop entries name the GTK application id as their window class', () {
    final context = _context();
    final wmClass = 'StartupWMClass=${context.linuxApplicationId}';

    for (final target in ['deb', 'rpm', 'appimage']) {
      expect(
        linuxDesktopEntry(context, context.makeConfig(target)),
        contains(wmClass),
        reason: target,
      );
    }
  });

  test('deb and rpm install the desktop entry under the application id', () {
    final context = _context();
    final id = context.linuxApplicationId;

    expect(
      debFiles(
        context,
        context.makeConfig('deb'),
      ).keys.where((path) => path.endsWith('.desktop')),
      ['usr/share/applications/$id.desktop'],
    );
    final spec = rpmSpec(context, context.makeConfig('rpm'));
    expect(
      RegExp(
        r'/applications/(\S+)\.desktop',
      ).allMatches(spec).map((match) => match[1]),
      [id, id],
    );
  });
}
