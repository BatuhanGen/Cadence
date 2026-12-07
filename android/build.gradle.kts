import java.io.File

fun copyDirectory(sourceDir: File, targetDir: File) {
    sourceDir.walkTopDown().forEach { source ->
        val relative = source.relativeTo(sourceDir)
        val target = File(targetDir, relative.path)
        if (source.isDirectory) {
            if (!target.exists()) {
                target.mkdirs()
            }
        } else {
            target.parentFile?.mkdirs()
            source.copyTo(target, overwrite = true)
        }
    }
}

// edge_veda 2.5.0 published package misses native "core" directory, but its
// Android build.gradle expects ../../core relative to pub cache package path.
// Keep that expected pub-cache path hydrated from the bundled local source.
val localAppData = System.getenv("LOCALAPPDATA")
val bundledEdgeVedaCore = rootDir.parentFile.resolve("edge-veda-main").resolve("core")
if (localAppData != null && bundledEdgeVedaCore.exists()) {
    val pubCacheCoreDir = File(localAppData).resolve("Pub\\Cache\\hosted\\pub.dev\\core")
    copyDirectory(bundledEdgeVedaCore, pubCacheCoreDir)
    println("Prepared edge_veda core at: ${pubCacheCoreDir.absolutePath}")
}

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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
