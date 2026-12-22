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

    // Some third-party Flutter plugins still declare old compileSdk versions
    // (33/34) while their transitive AndroidX dependencies require 37.
    // Force compileSdk 37 on every Android library/app module (reflection keeps
    // this script independent of the AGP legacy/new DSL class names).
    fun forceCompileSdk37() {
        val androidExt = project.extensions.findByName("android") ?: return
        try {
            var applied = false
            for (m in androidExt.javaClass.methods) {
                if (m.parameterTypes.size != 1) continue
                val t = m.parameterTypes[0]
                if (m.name == "setCompileSdk" && (t == Integer::class.javaObjectType || t == Integer.TYPE)) {
                    m.invoke(androidExt, 37)
                    applied = true
                } else if (m.name == "setCompileSdkVersion" && t == String::class.java) {
                    m.invoke(androidExt, "android-37")
                    applied = true
                }
            }
            if (!applied) {
                logger.warn("DocRadar: could not force compileSdk 37 for ${project.name}")
            }
        } catch (e: Throwable) {
            logger.warn("DocRadar: compileSdk override failed for ${project.name}: ${e.message}")
        }
    }
    plugins.withId("com.android.library") {
        forceCompileSdk37()
        if (!project.state.executed) {
            project.afterEvaluate { forceCompileSdk37() }
        }
    }
    plugins.withId("com.android.application") {
        forceCompileSdk37()
        if (!project.state.executed) {
            project.afterEvaluate { forceCompileSdk37() }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
