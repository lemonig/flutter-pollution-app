import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 阿里云移动推送凭据：优先取 local.properties（不入库），其次取 Gradle 属性，均无则留空（客户端降级，不影响其它功能）
val pushProps = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val aliyunPushKey: String = pushProps.getProperty("aliyun.push.appKey")
    ?: (project.findProperty("aliyun.push.appKey") as String?) ?: ""
val aliyunPushSecret: String = pushProps.getProperty("aliyun.push.appSecret")
    ?: (project.findProperty("aliyun.push.appSecret") as String?) ?: ""

android {
    namespace = "com.pcxx.water_ops_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.pcxx.water_ops_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // 阿里云移动推送（EMAS Push）：不写进 AndroidManifest，避免空值导致初始化异常
        buildConfigField("String", "ALIYUN_PUSH_APP_KEY", "\"$aliyunPushKey\"")
        buildConfigField("String", "ALIYUN_PUSH_APP_SECRET", "\"$aliyunPushSecret\"")
        buildConfigField("String", "ALIYUN_PUSH_CHANNEL_ID", "\"push_default\"")
    }

    buildFeatures {
        buildConfig = true
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")

            // 关闭 R8 压缩混淆。
            // 原因：高德地图 SDK 的 native 库在 JNI_OnLoad 里按【类名字符串】FindClass，
            // 混淆后类名被改写（com.amap.api.maps.MapsInitializer → rg），
            // 导致 libAMapOpenMap.so 加载时 JNI abort：java_class == null → 进接单页直接闪退；
            // 同时插件用反射调 MapsInitializer.updatePrivacyShow/Agree，类被改名后反射失效 → 地图白屏。
            // 若要重新开启混淆，必须先写好 android/app/proguard-rules.pro 并 keep
            // com.amap.api.** / com.autonavi.** / com.loc.**，否则会重现上述崩溃。
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 阿里云移动推送 4.x：本地 aar 全套（push + els + error + logger + utdid）
    implementation(fileTree(mapOf("dir" to "libs", "include" to listOf("*.aar", "*.jar"))))
    // ELS 长连接底层依赖 JNA（aar 形式带 libjnidispatch.so）；本地 aar 不传递依赖，必须显式声明
    implementation("net.java.dev.jna:jna:5.17.0@aar")

    // 高德定位：与 amap_map 插件内置的合并 SDK 严格同版本，只用于编译期引用类。
    // 运行时这些类由插件打包的 aar 提供，用 compileOnly 避免重复类冲突。
    // 版本必须与 amap_map-1.0.15/android/build.gradle 中的 3dmap-location-search 保持一致。
    compileOnly("com.amap.api:3dmap-location-search:10.1.200_loc6.4.9_sea9.7.4")
}

