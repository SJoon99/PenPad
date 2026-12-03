"""Build and sign the PenPad APK using Android SDK tools and JDK 17 or newer."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from xml.etree import ElementTree
from zipfile import ZIP_DEFLATED, ZipFile


MIN_SDK = 28
TARGET_SDK = 34
ANDROID = '{http://schemas.android.com/apk/res/android}'


def run(*arguments, env):
    subprocess.run([os.fspath(arg) for arg in arguments], check=True, env=env)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--jdk', required=True, type=Path)
    parser.add_argument('--android-jar', required=True, type=Path)
    parser.add_argument('--build-tools', required=True, type=Path)
    parser.add_argument('--zxing', required=True, type=Path)
    parser.add_argument('--zxing-license', required=True, type=Path)
    parser.add_argument('--keystore', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()

    env = os.environ.copy()
    if not env.get('PENPAD_KEY_PASSWORD'):
        parser.error('Set PENPAD_KEY_PASSWORD to the password for the penpad key.')
    env['JAVA_HOME'] = str(args.jdk.resolve())
    java_bin = args.jdk.resolve() / 'bin'
    android_jar = args.android_jar.resolve(strict=True)
    zxing = args.zxing.resolve(strict=True)
    zxing_license = args.zxing_license.resolve(strict=True)
    keystore = args.keystore.resolve(strict=True)
    tools = args.build_tools.resolve(strict=True)
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)

    source_root = Path(__file__).resolve().parent / 'android' / 'src' / 'main'
    manifest_path = source_root / 'AndroidManifest.xml'
    manifest = ElementTree.parse(manifest_path).getroot()
    version_code = manifest.attrib[f'{ANDROID}versionCode']
    version_name = manifest.attrib[f'{ANDROID}versionName']
    sources = sorted((source_root / 'java').rglob('*.java'))
    if not sources:
        parser.error(f'No Java sources in {source_root}.')

    with tempfile.TemporaryDirectory(prefix='penpad-build-', dir=output.parent) as temporary:
        build = Path(temporary)
        generated = build / 'generated'
        classes = build / 'classes'
        generated.mkdir()
        classes.mkdir()
        aapt2 = tools / 'aapt2.exe'
        linked = build / 'linked.apk'
        resources = []
        res_dir = source_root / 'res'
        if res_dir.is_dir():
            compiled = build / 'res.zip'
            run(aapt2, 'compile', '--dir', res_dir, '-o', compiled, env=env)
            resources.append(compiled)
        run(
            aapt2, 'link', '-I', android_jar, '--manifest', manifest_path,
            '--java', generated, '--min-sdk-version', str(MIN_SDK),
            '--target-sdk-version', str(TARGET_SDK), '--version-code', version_code,
            '--version-name', version_name, '-o', linked, *resources, env=env,
        )

        run(
            java_bin / 'javac.exe', '-encoding', 'UTF-8', '--release', '8',
            '-classpath', os.pathsep.join(map(str, (android_jar, zxing))),
            '-d', classes, *sources, *sorted(generated.rglob('*.java')), env=env,
        )
        classes_jar = build / 'classes.jar'
        run(java_bin / 'jar.exe', 'cf', classes_jar, '-C', classes, '.', env=env)
        run(
            java_bin / 'java.exe', '-cp', tools / 'lib' / 'd8.jar', 'com.android.tools.r8.D8',
            '--release', '--lib', android_jar, '--min-api', str(MIN_SDK),
            '--output', build, classes_jar, zxing, env=env,
        )
        with ZipFile(linked, 'a', compression=ZIP_DEFLATED) as apk:
            for dex in sorted(build.glob('classes*.dex')):
                apk.write(dex, dex.name)
            apk.write(zxing_license, 'assets/third-party/ZXing-Apache-2.0.txt')

        aligned = build / 'aligned.apk'
        signed = build / 'signed.apk'
        run(tools / 'zipalign.exe', '-f', '4', linked, aligned, env=env)
        signer = [java_bin / 'java.exe', '-jar', tools / 'lib' / 'apksigner.jar']
        run(
            *signer, 'sign', '--ks', keystore, '--ks-key-alias', 'penpad',
            '--ks-pass', 'env:PENPAD_KEY_PASSWORD', '--key-pass', 'env:PENPAD_KEY_PASSWORD',
            '--v4-signing-enabled', 'false', '--out', signed, aligned, env=env,
        )
        run(*signer, 'verify', '--verbose', signed, env=env)
        run(tools / 'zipalign.exe', '-c', '4', signed, env=env)
        shutil.copyfile(signed, output)


if __name__ == '__main__':
    main()
