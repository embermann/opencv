# OpenCV for Java with native libraries

The Java bindings of [OpenCV](https://opencv.org) and its native libraries for seven platforms, in one jar. Add the jar as a Maven dependency and call one method to load the library: nothing has to be installed on the machine that runs your application.

This repository continues [openpnp/opencv](https://github.com/openpnp/opencv), whose last release is OpenCV 4.9.0. The loader, `nu.pattern.OpenCV`, is unchanged. The `org.opencv` classes are OpenCV's own: version 5 of this package brings OpenCV 5, which moved and removed some of them (see [Coming from 4.x](#coming-from-4x)).

## Usage

### Dependency

```xml
<dependency>
  <groupId>io.github.embermann</groupId>
  <artifactId>opencv</artifactId>
  <version>5.1.0-0</version>
</dependency>
```

The jars are also on the [releases page](../../releases), together with a description of what changed in each version.

### Versions

A version has the form `x.y.z-s`: `x.y.z` is the OpenCV version and `s` is the build of this package for that OpenCV version. `4.14.0-1` is build 1 of the package for OpenCV 4.14.0.

| Version | Where to get it |
|---|---|
| `4.14.0-1` and later | Maven Central, as `io.github.embermann:opencv` |
| `4.14.0-0` | The [releases page](../../releases) only. Its group ID is still `org.openpnp`. |
| `4.9.0-0` and earlier | Maven Central, as [`org.openpnp:opencv`](https://central.sonatype.com/artifact/org.openpnp/opencv), published by OpenPnP |

### Coming from `org.openpnp:opencv`

Change the group ID and the version in your dependency. If another dependency of your project still brings in `org.openpnp:opencv`, exclude it there: both jars contain the same classes.

### Coming from 4.x

OpenCV 5 is not a drop-in replacement for OpenCV 4. OpenCV's [migration guide](https://github.com/opencv/opencv/wiki/OpenCV-4-to-5-migration) describes every change; for Java code these are the ones that stop it from compiling:

| OpenCV 4 | OpenCV 5 |
|---|---|
| `org.opencv.features2d` | `org.opencv.features` (`Features2d` is now `Features`) |
| `org.opencv.calib3d` | `org.opencv.geometry` (`Geometry`), `org.opencv.calib` (`Calib`) and `org.opencv.stereo` |
| Shape functions of `Imgproc`: `convexHull`, `minAreaRect`, `boundingRect`, `contourArea`, `approxPolyDP`, `fitEllipse`, `getRotationMatrix2D`, `getPerspectiveTransform`, ... | `Geometry`, with the same arguments |
| `Imgproc.goodFeaturesToTrack` | `Features.goodFeaturesToTrack` |
| `org.opencv.ml`, `CascadeClassifier`, `HOGDescriptor`, `AKAZE`, `BRISK`, `KAZE`, `AgastFeatureDetector`, the bag-of-words classes, `TrackerGOTURN` | Not in this package. OpenCV moved them to its contrib repository, which is not built here. |
| `Dnn.readNetFromCaffe`, `readNetFromDarknet`, `readNetFromTensorflow`, `readNetFromTorch` | Removed by OpenCV. Convert the model to ONNX. |

`ci/api-allowlist.txt` lists every public class and member of `4.14.0-1` that `5.1.0-0` no longer has. `4.14.0-1` is the last version with the OpenCV 4 API.

### Requirements

- **Java 11 or newer.** OpenCV's Java bindings now release native memory with `java.lang.ref.Cleaner` instead of `finalize()`. `4.9.0-0` is the last version that runs on Java 8.
- On Java 24 and newer the JVM prints a warning when this package loads its native library. Start the JVM with `--enable-native-access=ALL-UNNAMED` to allow native access without the warning.

### API

Typically, using the upstream [OpenCV Java bindings involves loading the native library](http://docs.opencv.org/doc/tutorials/introduction/desktop_java/java_dev_intro.html#java-sample-with-ant) as follows:

```java
static {
  System.loadLibrary(org.opencv.core.Core.NATIVE_LIBRARY_NAME);
}
```

Fortunately, this is unchanged except for one caveat. To use the native libraries included with this package, first call [`nu.pattern.OpenCV.loadShared()`](src/main/java/nu/pattern/OpenCV.java).

**Note: In Java 12+ loadShared() is not available. Use loadLocally() instead, and see notes below.**

This call will—exactly once per class loader—first attempt to load from the system-wide installation (exactly as if `System.loadLibrary(org.opencv.core.Core.NATIVE_LIBRARY_NAME);` were called without any preceding steps). If that fails, the loader will select a binary from the package appropriate for the runtime environment's operating system and architecture. It will write that native library to a temporary directory (also defined by the environment), add that directory to `java.library.path`. _This involves writing to disk_, so consider the implications. Temporary files will be garbage-collected on clean shutdown.

This approach keeps most clients decoupled from this package and its loader. As long as this is done sufficiently early in execution, any library using the OpenCV Java bindings can use the usual load call as documented by the OpenCV project.

There are, however, cases where Java class loaders are frequently changing (_e.g._, application servers, SBT projects, Scala worksheets), and [spurious attempts to load the native library will result in JNI errors](https://github.com/PatternConsulting/opencv/issues/7). As a partial work-around, this package offers an alternative API, [`nu.pattern.OpenCV.loadLocally()`](src/main/java/nu/pattern/OpenCV.java), which—also exactly once per class loader—extracts the binary appropriate for the runtime platform, and passes it to `System#load(String)`. Ultimately, this may eventually load the library redundantly in the same JVM, which could be unsafe in production. Use with caution and understand the implications.

It's recommended developers using any JNI library read further:

- [JNI 1.2 Specifications: Library and Version Management](http://docs.oracle.com/javase/7/docs/technotes/guides/jni/jni-12.html#libmanage)
- [Holger Hoffstätte's Comments on Native Libraries, Class Loaders, and Garbage Collection](https://groups.google.com/forum/#!msg/ospl-developer/J4i6cF6yPk0/-3Jm3Qs_HDwJ)

## Supported platforms

| OS | Architecture | Built for |
|---|---|---|
| Linux | x86_64 | glibc 2.29 or newer |
| Linux | ARMv8 (arm64, aarch64) | glibc 2.29 or newer |
| Linux | ARMv7 (arm) | glibc 2.29 or newer |
| macOS | Intel | macOS 11 or newer |
| macOS | Apple silicon (arm64) | macOS 11 or newer |
| Windows | x86_64 | |
| Windows | x86_32 | |

The Windows libraries are OpenCV's own release builds. CI loads each library on Java 11 to 25 (32-bit Windows: 11 and 17), on Ubuntu 20.04 to 24.04, macOS 15 and Windows Server 2025. The Apple-silicon library is the exception for now: CI builds and inspects it but does not load it, because GitHub's Apple-silicon runners are often unavailable.

## Debugging

[Java logging](http://docs.oracle.com/javase/8/docs/api/java/util/logging/package-summary.html) is used to produce log messages from `nu.pattern.OpenCV`.

## Building and releasing

GitHub Actions builds the native libraries, packages the jar and tests it on the platforms above, for each pull request and for each push to `develop`. The jar is in the `dist` artifact of the run.

The OpenCV version that gets built is taken from the version in `pom.xml`: `5.1.0-0` builds OpenCV 5.1.0.

Every build is compared with the previous release, `4.14.0-1` (see [`ci/`](ci)). The build fails if a native library needs a newer glibc, libstdc++ or macOS than before, links against additional system libraries, lacks a function the Java classes call, was built without a module or codec it used to have, or if a public class or method has disappeared. Differences that were looked at and accepted are listed in `ci/api-allowlist.txt` and `ci/config-allowlist.txt`.

To release a version:

1. Set it in `pom.xml` and merge that into `develop`.
2. Push the tag `v` followed by the version, for example `v4.14.0-1`. CI refuses a tag that does not match `pom.xml`.
3. CI builds and tests as usual, then signs the jars, uploads them to the [Maven Central Portal](https://central.sonatype.com/publishing/deployments) and, once the Portal has validated them, attaches them to a GitHub release.
4. Press **Publish** on the deployment in the Portal. Until then nothing is on Maven Central and the deployment can be dropped; after that the version can never be changed or removed.

The release needs four repository secrets:

| Secret | Value |
|---|---|
| `CENTRAL_TOKEN_USERNAME`, `CENTRAL_TOKEN_PASSWORD` | A user token of the Portal account that owns the `io.github.embermann` namespace |
| `GPG_PRIVATE_KEY` | The signing key, ASCII-armored (`gpg --armor --export-secret-keys <key id>`). Its public key has to be on `keyserver.ubuntu.com` or `keys.openpgp.org`. |
| `GPG_PASSPHRASE` | The passphrase of that key |

## Acknowledgements

- [Michael Ahlers](https://github.com/michaelahlers) created this package at Pattern, as [`nu.pattern:opencv`](https://github.com/PatternConsulting/opencv).
- [Jason von Nieda](https://github.com/vonnieda) maintained it for OpenPnP, as [`org.openpnp:opencv`](https://github.com/openpnp/opencv), up to OpenCV 4.9.0.
- [Greg Borenstein](https://github.com/atduskgreg), whose advice and [OpenCV for Processing](https://github.com/atduskgreg/opencv-processing) project informed this package's development.
- [Alex Osborne](https://github.com/ato), for helpful [utility class producing temporary directories with Java NIO that are properly garbage-collected on shutdown](https://gist.github.com/ato/6774390).
