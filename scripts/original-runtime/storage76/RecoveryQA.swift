import Foundation
@main struct RecoveryQA {
 static func main() throws {
    let fm=FileManager.default, root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let game=root.appendingPathComponent("private"), pub=root.appendingPathComponent("Documents")
    try fm.createDirectory(at:game,withIntermediateDirectories:true)
    try fm.createDirectory(at:pub,withIntermediateDirectories:true)
    let old=game.appendingPathComponent(ResourcePackageRemoval.recoveryName)
    func write(_ n:String) throws {try fm.createDirectory(at:old,withIntermediateDirectories:true);try Data("mine".utf8).write(to:old.appendingPathComponent(n))}
    try write("personal.txt")
    try ResourcePackageRemoval.retireRecovery(in:game,recoveredFiles:pub)
    let copy=try fm.contentsOfDirectory(at:pub,includingPropertiesForKeys:nil);precondition(copy.count==1)
    let restored=try Data(contentsOf:copy[0].appendingPathComponent("personal.txt"));precondition(restored==Data("mine".utf8))
    try write("safe.txt");try fm.createSymbolicLink(at:old.appendingPathComponent("do-not-export"),withDestinationURL:game)
    do {try ResourcePackageRemoval.retireRecovery(in:game,recoveredFiles:pub);fatalError("unsafe public export")}catch is ResourcePackageRemoval.UnsafePackage {}
    precondition(fm.fileExists(atPath:old.appendingPathComponent("safe.txt").path))
    let final=try fm.contentsOfDirectory(at:pub,includingPropertiesForKeys:nil);precondition(final.count==1)
    print("PASS: user-edited leftovers remain recoverable; private symlink is not exported")
 }
}
