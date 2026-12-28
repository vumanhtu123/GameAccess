import json,plistlib,subprocess,sys,tempfile,time
from pathlib import Path

binary=Path(sys.argv[1]).resolve()
results=[]
with tempfile.TemporaryDirectory(prefix='gac-exit-policy-') as folder:
    folder=Path(folder);testid='deadline-test';deadline=time.time()+3.0
    def launch(when,identifier=testid):
        return subprocess.Popen([str(binary),str(folder),str(when),identifier],stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
    first=launch(deadline)
    ready_until=time.monotonic()+2
    while not (folder/(testid+'.plist')).exists() and first.poll() is None and time.monotonic()<ready_until:time.sleep(.02)
    assert first.poll() is None,'Exited before deadline'
    assert not plistlib.loads((folder/(testid+'.plist')).read_bytes())['Expired']
    first.terminate();first.communicate(timeout=2)
    second_start=time.monotonic();second=launch(deadline);second.communicate(timeout=4)
    assert second.returncode==0
    elapsed=time.monotonic()-second_start
    assert .2<elapsed<3.5,'Relaunch did not keep the original fixed deadline'
    assert plistlib.loads((folder/(testid+'.plist')).read_bytes())['Expired']
    results.append({'case':'deadline_and_relaunch_before_expiry','passed':True,'remaining_seconds':round(elapsed,3)})
    started=time.monotonic();third=launch(time.time()+3600);third.communicate(timeout=2)
    assert third.returncode==0 and time.monotonic()-started<2
    results.append({'case':'expired_latch_wins_over_later_deadline','passed':True})
    started=time.monotonic();past=launch(time.time()-60,'already-expired');past.communicate(timeout=2)
    assert past.returncode==0 and time.monotonic()-started<2
    assert plistlib.loads((folder/'already-expired.plist').read_bytes())['Expired']
    results.append({'case':'first_open_after_deadline_exits_immediately','passed':True})
    reset=launch(time.time()+60,'new-test-id')
    time.sleep(.2);assert reset.poll() is None
    reset.terminate();reset.communicate(timeout=2)
    results.append({'case':'separate_test_id_is_independent','passed':True})
print(json.dumps({'host_process_tests':results,'note':'Same exit engine on macOS; iPhone behavior not yet device-tested.'},indent=2))
