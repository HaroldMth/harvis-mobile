allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android") ?: return@afterEvaluate
        val ok =
            runCatching {
                    ext.javaClass
                        .getMethod("setCompileSdk", Integer::class.java)
                        .invoke(ext, 36)
                }
                .isSuccess
        if (!ok) {
            runCatching {
                ext.javaClass
                    .getMethod("setCompileSdkVersion", Int::class.java)
                    .invoke(ext, 36)
            }
        }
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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
