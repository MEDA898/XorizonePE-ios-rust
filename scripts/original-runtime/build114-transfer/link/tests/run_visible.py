#!/usr/bin/env python3
"""Real plan + real view's computed/lifecycle methods, stripped only of SwiftUI rendering and wrappers."""
from pathlib import Path
import tempfile,subprocess,os
root=Path(__file__).resolve().parents[1]
tests=root/'tests'
args=__import__('argparse').ArgumentParser()
args.add_argument('--payload-dir',type=Path,default=root/'visible'); a=args.parse_args()
payload=a.payload_dir
link=(payload/'LauncherChatTelegram.methods.swift').read_text()
btn=(payload/'TelegramLinkButton.swift').read_text()
stub=(tests/'before.swift').read_text().replace('    var generation = UUID()', '    var signedIn = true\n    var generation = UUID()')
card=btn[btn.index('struct HorizonAccountPlanCard: View {'):]
lstates=card[card.index('    private struct Key:'):card.index('    var body: some View')]+card[card.index('    @MainActor private func update('):]
# The rest is verbatim from the source in the app, including key, display, title, account+scene guards and async reload loop.
header='\nenum HPEFixtureScene { case active, background }\n@MainActor final class ViewLogicFixture {\n let model = LauncherChatModel()\n var phase = HPEFixtureScene.active\n var retry = 0\n var ru = true\n private var sample: Sample?\n'
testsuite=(tests/'after.swift').read_text()
calls=testsuite.index('        print("PASS')
testsuite=testsuite[:calls]+'        count += try await ViewLogicFixture().check()\n'+testsuite[calls:]
src=stub+'\n'+link+'\n'+header+lstates+'\n'+(tests/'view_test.swift.inc').read_text()+'\n'+testsuite
with tempfile.TemporaryDirectory() as td:
 d=Path(td);fixture=d/'fixture.swift';fixture.write_text(src)
 subprocess.run([os.environ.get('SWIFTC','swiftc'),'-parse-as-library',str(fixture),'-o',str(d/'test')],check=True)
 subprocess.run([str(d/'test')],check=True)
