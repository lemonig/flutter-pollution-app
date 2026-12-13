allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// amap_map 1.0.15 自身声明 compileSdk 35，但它依赖的 flutter_plugin_android_lifecycle
// 要求下游用 36 及以上编译，否则 checkDebugAarMetadata 直接失败。
// 这里在插件模块完成配置后统一抬到 36——只改编译版本，不动它的代码与 targetSdk。
subprojects {
    if (name != "app") {
        afterEvaluate {
            val androidExt = extensions.findByName("android") ?: return@afterEvaluate
            val setter = androidExt.javaClass.methods.firstOrNull { m ->
                m.name == "compileSdkVersion" &&
                    m.parameterTypes.size == 1 &&
                    m.parameterTypes[0] == Int::class.javaPrimitiveType
            }
            try {
                setter?.invoke(androidExt, 36)
            } catch (_: Exception) {
                // 个别插件不是 AGP 模块，忽略即可
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
