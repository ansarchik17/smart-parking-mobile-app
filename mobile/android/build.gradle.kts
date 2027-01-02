allprojects {
    repositories {
        google()
        mavenCentral()
        // The native part of the 2GIS map SDK (dgis_mobile_sdk_full).
        maven { url = uri("https://artifactory.2gis.dev/sdk-maven-release") }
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

// dgis_mobile_sdk_full compiles its Kotlin for Java 8 and its Java for the
// default 11, and the build stops on the difference. Kotlin follows Java here.
subprojects {
    if (name == "dgis_mobile_sdk_full") {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile>().configureEach {
            compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
