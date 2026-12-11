// Prints how the packaged native library was built.
// Run by ci/smoke-test.sh as: java -cp <opencv jar> ci/BuildInfo.java
public class BuildInfo {
    public static void main(String[] args) {
        nu.pattern.OpenCV.loadLocally();
        System.out.println(org.opencv.core.Core.getBuildInformation());
    }
}
