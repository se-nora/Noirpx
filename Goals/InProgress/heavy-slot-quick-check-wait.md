---
id: heavy-slot-quick-check-wait
title: Analyze whether quick checks can stop waiting behind slow runs
status: inprogress
priority: 9
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

Quick checks, full checks, full compiles and unit test runs share one machine-wide pool, `heavy`, with 2 slots,
served in arrival order (`~/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh`). A short run can wait
behind long ones. Observed 2026-12-26: a quick check had not started after 11 minutes, third in the queue behind
two unit test runs; both slots were held by quick checks already running for 14 and 16 minutes; load average
was about 72.

## Scope

- Measure from the existing logs and slot records: queued time against run time per kind of run, and what quick
  checks take on an idle and on a loaded machine.
- Find where the time goes: waiting, too much work counted as "quick", or slowdown from load (including work
  that runs outside the pool).
- Compare options against the current pool, for example a reserved slot or priority for short runs, taking the
  slot per step instead of per whole checks run, a different slot count, or a smaller quick set. Include the
  effect on timing-sensitive tests and on starvation of long runs.
- Non-goals: implementing the change, weakening the merge gate.

## Acceptance

- `## Result` holds the measured figures and states whether a meaningful improvement exists.
- If one does, it names the recommended change with its expected saving and risks, and files a follow-up goal for
  it. If none does, it says why.
- What could not be measured is listed.

## Result

### Verdict

No meaningful improvement shown, so no follow-up goal is filed. No option passes. The direct saving of (d), a
smaller quick set, alone misses the saving bar; priority, a reserved slot, a slot per step, a third slot, and (d)
with its effect on the queue cannot be settled. The missing record is a grant log: kind, arrival, grant and
release for every run. The problem is real: recorded passing quick runs spent 59% of their time to result waiting
(merge checks: 6%).

### Data (all cut off at 2026-12-27T00:00:00)

- Merge checks: `run.log` merge lines with one checks run, from 2026-12-14T15:46 (n=191, 104 of them merged).
- Quick checks: 29 runs, 12-20 to 12-26 (24 passed, 5 failed or cut). 23 have a wait, from kept check logs and
  task outputs; against pass records in `metrics.local.jsonl` 21 are `ok`, 2 `unchecked`, none suspect. The other
  6 (`run-only`, all passed) survive only as the output of a wait on a log that is gone: run time known, wait not.
- Only surviving logs count, so long or cut runs are likely under-counted.

Seconds as median, p90, max; run and wait + run cover passed or merged runs only. Compile-only and unit-only runs
have no start record (upper bounds in the log table below). iOS checks runs: no usable record.

| Kind | n wait / run / both | Wait | Run | Wait + run |
| --- | --- | --- | --- | --- |
| quick | 23 / 24 / 18 | 408, 2502, 7646 | 739, 1155, 1807 | 1243, 3366, 9453 |
| merge gate (full), from 12-14 | 191 / 104 / 104 | 0, 674, 4799 | 2868, 4120, 5724 | 2922, 4443, 8759 |
| merge gate (full), from 12-20 | 77 / 44 / 44 | 19, 903, 4799 | 3211, 4394, 4806 | 3472, 4715, 8759 |

### Quick checks with and without a recorded neighbour

`loaded`: a known slot holder covers at least half of the run. `some`: covers part. `none`: no known holder, but
another goal's pass was active, so not proven idle. `low`: neither; there is no such run, so no idle sample.

| Passing quick runs (s) | loaded (median, p90) | some (values) | none (median, p90) |
| --- | --- | --- | --- |
| runs (of them with step times) | 8 (5) | 3 (2) | 13 (11) |
| whole run | 877, 1807 | 746, 1074, 1608 | 645, 864 |
| unit tests per 1000 tests | 100, 105 | 145, 146 | 70, 91 |
| watchdog self-test | 218, 1276 | 218, 222 | 131, 219 |
| footprint self-test | 45, 47 | 46, 48 | 46, 47 |

`loaded` runs are slower, but `none` is not proven idle and the suite and the watchdog step changed during the week
(watchdog 131 to 132 s up to the morning of 12-23, then 218 to 224 s; one run 1276 s, one cut off by its failure
at 80 s), so this does not measure load.

### Where the time goes

- Waiting: 59% of quick time to result (`ok` runs 62%; 47% without the `cave-exit-reachability` worktree, which
  has one run that waited 7646 s). Goal passes spent 27% of their wall time queued, over all kinds of run.
- Size of the quick set (median share of run): unit tests 51% (346 s), `hosted-test-watchdog self-test` 24%
  (132 s), `footprint-run self-test` 6% (46 s), the rest about 10%.
- Load inside the pool: its effect cannot be separated (above). Outside the pool: only a proxy, other goal passes
  active during the run: 3 or 4, median run 685 s (n=21); 5 or more, 746, 1100 and 1608 s (n=3); never fewer than 3.

### Options

Saving is quick time to result at median / p90, today 1243 / 3366 s. An option must save 25% or 5 min on quick,
grow `--full` by at most 10%, not starve long runs, and load timing-sensitive tests no more.

| Option | Quick saving (s) | `--full` effect | Timing tests | Starvation | Basis | Result |
| --- | --- | --- | --- | --- | --- | --- |
| (a1) priority, a waiting full run passed at most 1 or 2 times | 0 to 569 / 0 to 1758 | merge p90 0 to +25% (cap 1), +51% (cap 2) | meets: still 2 runs | meets with cap | derived | cannot settle |
| (a2) 1 of the 2 slots kept for quick | 0 to 569 / 0 to 1758 | merge median at least +3%, p90 at least +8%, no upper bound | meets | meets | derived | cannot settle |
| (b) a slot per step | 0 to 569 / 0 to 1758, less new queueing | 0 to unknown; a full run queues at every step | meets | meets (arrival order) | guess | cannot settle |
| (c) third slot, or fewer workers per run | 0 to 569 / 0 to 1758 | not shown | not shown | meets | guess | cannot settle |
| (d) quick without the watchdog and footprint self-tests | direct 264 (21%) / 265 (8%) | none | none | meets | measured | cannot settle (direct saving alone fails) |

(a1) priority. Without a cap, full runs can starve.

- A cap can leave a quick run behind a full run, so the least saving is 0. If the cap never applied, the records
  put the saving at 0 to 569 s (median) and 575 to 1758 s (p90). The 575 s rests on the `cave-exit-reachability`
  runs: without them that bound saves nothing.
- One median quick run passing a merge grows a median merge by 25%. A merge can absorb on average 0.40 such runs
  (0.60 at p90) within 10%, and free slot time allows up to 112 quick runs a day.
- Cross-check from conservation of slot time, approximate: mean `--full` growth is at most 16% to 42%.

(a2) reserved slot. The least `--full` growth replays the merge checks through one slot, arrival times held fixed,
with no other traffic. Merge check run time alone averaged 22.1 slot-hours a day (12-15 to 12-26), with 2 of 12
days above 24 h (most 36.2), and one slot would have to hold that and everything else that is not quick.

(c) The unit runner already starts one job per CPU core in each run. Nothing measured says what a third run, or
fewer workers, does to run time.

(d) by itself and by variant (`apps`: app builds ran; `gatetest`: the `memory-headroom-gate` self-test ran):

- 264 / 265 s is the direct saving, under both bars. Runs queued behind shorter quick runs would also start
  sooner; by how much is unknown (lower bound 0, not counted). After removal the median is 979 s and the 300 s bar
  needs 943 s (1243 less 300): two rows would have to start sooner, by 36 s (`ragdoll-witch-raster`, waited 366 s)
  and 16 s (`wand-panels`, waited 149 s). The p90, 3101 s, must reach 3066 s (3366 less 300): one row
  (`ragdoll-witch-cutover`, waited 2502 s) would have to start 35 s sooner.
- Watchdog alone saves 218 (18%) / 219 (7%) directly, footprint alone 46 / 46, each under both bars. `ok` runs
  alone give the same medians and p90s.
- Of the known variants only `noapps+nogatetest` has 5 or more runs (11, 9 passed): median 1010 -> 832 (18%), p90
  9453 -> 8130. That 1323 s is one `cave-exit-reachability` run whose watchdog step took 1276 s; without that
  worktree the pooled p90 goes 2651 -> 2475. Others: `apps+gatetest` 2, `apps+nogatetest` 4, `noapps+gatetest` 3,
  `apps+stepsunknown` 3, `unknown` 6 (the `run-only` rows).
- This assumes those runs could skip both steps. A branch that changes either script could not: a safe form runs
  them in `--quick` when the script or what it tests changed since the merge base.
- The median depends on the sample. Had the six `run-only` runs waited 0 s it would be about 1010 -> 832 (18%).
  Other waits can bring it nearer 25%, but, taking at most 270 s saved per run, none take the direct saving to
  25% or 300 s. At p90 only waits of at least 7275 s by two of the six could change that.

### Recommendation

Change nothing now; no option passes. The direct saving of (d), 21% (4.4 min) at the median and 8% at p90, alone
fails; with its queue effect it cannot be settled. In (a1) the saving depends on how often the cap applies and the
`--full` effect spans 10%. In (a2) the `--full` floor is under 10% with no ceiling, and the saving depends on the
unknown queue. (b) and (c) have no record of their effects. A grant log in the pool would settle (a1), (a2), most
of (b) and the queue effect of (d) (replay the logged runs with shorter quick runs); (c) also needs a timed trial.

### Not measured

- Who held most slots, load average, CPU use outside the pool, quick checks on an idle machine, runs whose output
  was not kept, iOS checks runs, and the opencode command history (not inspected).
- No queue simulation: too few holders are known to calibrate it.

### From logs, not reproducible after pruning (none of these carries the verdict)

| Item | Figure |
| --- | --- |
| checks log segments started before the cutoff | 60 = 29 quick rows (6 `run-only`) + 31 full |
| copies left out: merge-gate runs already in `run.log` / no `total` line | 4 / 3 (one a quick run with no other record) |
| ends of logs, none added: merge-gate full runs (3103 to 4715 s; a derived wait would include earlier attempts) | 15 |
| ends of logs, none added: the 1608 s quick row again (wait 0) / 207 and 212 s merge runs of 12-08 (waits 3, 3) | 1 / 2 |
| known slot holders before / after merging records of one run | 268 / 247 |
| known holder slot-seconds in recorded quick waits | 16153 of 2 x 23607 (34%) |
| full run (median, p90, max): time (n=27); first wait, logs that have it (n=15) | 3929, 4195, 4806; 483, 1961, 2683 |
| steps per passing run, full / quick (median) | 35 / 15 |
| longest full steps (median): hosted tests Release / unit and slow / thread sanitizer replay | 1197 / 846 / 671 |
| memory headroom gate step (full logs from 12-24, n=21; median, max) | 0, 1 |
| unit-only (n=10; median, p90, max): wait upper bound; run | 159, 437, 715; 204, 684, 691 |
| compile (n=20): wait upper bound, may hold no queueing at all; run | 574, 2587, 4088; 82, 166, 221 |

### Reproduce

Check logs get pruned, so the per-run rows are kept here (seconds; empty = unknown). `wait` = first step start
minus log file creation. `run_s` = first step start to the `total` line. `run-only` rows have only the `total`;
their `start` is the wait output's last write minus `total` (approximate). `passes` = other goals' passes
overlapping the run. `new_wait_min` = wait under priority if both slots are known to be held at arrival, else 0.
`new_wait_max` = wait to the next known release, one release later per quick run already waiting, at most `wait`;
it assumes no unrecorded quick run was ahead.

```csv quick-runs
run,start,variant,outcome,flag,wait,run_s,unit_s,tests,watchdog_s,footprint_s,label,passes,new_wait_min,new_wait_max
save-creature-id-allocator-overflow:checks-quick.log,2026-12-20T20:49:10,apps+stepsunknown,failed,ok,0,,310,4313,,,none,3,0,0
save-creature-id-allocator-overflow:checks-quick2.log,2026-12-20T21:00:20,apps+nogatetest,pass,ok,0,516,261,4313,131,46,none,3,0,0
headless-host-surface-wait-hang-limit:checks-quick.log,2026-12-21T06:56:35,apps+nogatetest,pass,ok,509,777,237,4317,131,45,none,3,0,509
creature-material-trails:checks.log,2026-12-21T17:11:52,noapps+nogatetest,pass,ok,0,434,213,4448,131,47,none,4,0,0
sanctuary-gameplay-space:brief-b-checks.log,2026-12-21T20:45:41,apps+stepsunknown,failed,ok,0,,317,4448,,,none,4,0,0
material-thermal-model:m0-checks.log,2026-12-22T02:43:45,noapps+nogatetest,failed,ok,0,,242,4442,131,45,none,4,0,0
material-thermal-model:m0-checks2.log,2026-12-22T02:51:44,noapps+nogatetest,pass,ok,0,464,241,4442,131,45,none,3,0,0
snapshot-incremental-large-world-gate:checks-quick.log,2026-12-22T09:06:10,noapps+nogatetest,pass,ok,0,535,312,4433,132,45,loaded,3,0,0
snapshot-incremental-large-world-gate:qa-checks.log,2026-12-22T09:30:36,noapps+nogatetest,pass,ok,0,541,309,4432,131,46,none,4,0,0
session-best-death-latch:checks-quick.log,2026-12-22T14:09:25,apps+nogatetest,pass,ok,1551,1100,446,4454,131,45,loaded,5,0,1551
session-best-death-latch:qa-checks-quick.log,2026-12-22T14:58:33,noapps+nogatetest,pass,ok,408,602,370,4454,131,47,none,4,0,408
callsite-migrate-to-core-input:qa-checks.log,2026-12-22T21:28:26,apps+nogatetest,pass,ok,0,674,269,4453,132,45,none,4,0,0
sanctuary-shop-compact-layout:checks.log,2026-12-23T06:25:00,noapps+nogatetest,pass,ok,1563,581,346,4457,131,46,none,4,0,1563
cave-exit-reachability:checks-quick.log,2026-12-23T14:33:12,noapps+nogatetest,pass,ok,7646,1807,428,4492,1276,47,loaded,4,0,984
cave-exit-reachability:b2a/checks.log,2026-12-23T17:41:41,noapps+nogatetest,pass,ok,2536,645,325,4514,224,46,none,4,0,1430
checks-build-gate-selftest-saturated-runs:task-btihkueqx,2026-12-24T00:53:45,unknown,pass,run-only,,633,,,,,loaded,4,,
world-biome-hazards:test-checks-quick.log,2026-12-24T15:09:11,noapps+nogatetest,failed,ok,1342,,352,4605,220,45,none,5,0,1342
world-biome-hazards:test-checks-quick-2.log,2026-12-24T16:35:45,noapps+nogatetest,pass,ok,1670,739,420,4605,219,45,none,4,0,1670
spell-payload-modifier-application:task-b42t84p0w,2026-12-24T20:44:39,unknown,pass,run-only,,685,,,,,none,4,,
streamed-pocket-tick-cost:task-btqponhxr,2026-12-25T16:03:12,unknown,pass,run-only,,746,,,,,some,5,,
ragdoll-publish:task-bmt2dbcpt,2026-12-25T17:30:21,unknown,pass,run-only,,836,,,,,loaded,3,,
ragdoll-witch-raster:task-b1a0x5qvl,2026-12-26T00:03:39,unknown,pass,run-only,,985,,,,,none,4,,
audio-fire-crackle-loop:task-b9j1d4luz,2026-12-26T01:18:44,unknown,pass,run-only,,1155,,,,,loaded,4,,
ragdoll-witch-raster:task-b31df3gw2,2026-12-26T01:26:52,apps+gatetest,pass,ok,366,877,519,4964,218,46,loaded,4,0,366
ragdoll-witch-cutover:test-checks-quick.log,2026-12-26T15:29:24,noapps+gatetest,pass,ok,2502,864,537,5069,219,46,none,4,0,2502
liquid-flow-bench-remeasure:qa/checks.log,2026-12-26T20:49:38,noapps+gatetest,pass,ok,1473,1102,517,5048,218,45,loaded,3,0,1473
streamed-run-flask:qa-checks-quick.log,2026-12-26T21:08:02,apps+stepsunknown,failed,ok,1851,,482,5061,80,,loaded,5,0,1849
wand-panels-effective-recharge:test-stage-checks.log,2026-12-26T22:27:15,noapps+gatetest,pass,unchecked,149,1074,737,5069,218,46,some,4,0,149
ragdoll-witch-cutover:quick-checks.log,2026-12-26T22:41:40,apps+gatetest,pass,unchecked,788,1608,744,5101,222,48,some,5,0,788
```

Run from the repository root. Quick figures:

```sh
python3 -I -c '
import csv,glob,math,collections as C
t=open(glob.glob("Goals/*/*heavy-slot-quick-check-wait.md")[0]).read()
r=list(csv.DictReader(t.split("```csv quick-runs\n")[1].split("```")[0].splitlines()))
p=lambda v,f: sorted(v)[math.ceil(f*len(v))-1]; n=lambda x,k: float(x[k] or 0); tot=lambda x: n(x,"wait")+n(x,"run_s")
show=lambda name,v: print(name,"n",len(v),*([p(v,.5),p(v,.9),max(v)] if len(v)>=5 else [sorted(v)]))
for k in ("outcome","flag","variant","label"): print(k,dict(C.Counter(x[k] for x in r)))
print("starts",min(x["start"] for x in r),max(x["start"] for x in r))
V="noapps+nogatetest"; ok=[x for x in r if x["flag"]=="ok"]; nc=[x for x in r if not x["run"].startswith("cave-exit-reachability")]
for tag,s in (("all",r),("ok",ok),("no-cave-exit",nc),(V,[x for x in r if x["variant"]==V])):
    d=[x for x in s if x["outcome"]=="pass"]; w=[x for x in d if x["wait"]]
    show(tag+" wait",[n(x,"wait") for x in s if x["wait"]]); show(tag+" run",[n(x,"run_s") for x in d]); show(tag+" total",[tot(x) for x in w])
    for c in (["watchdog_s"],["footprint_s"],["watchdog_s","footprint_s"]): show(tag+" without "+"+".join(c),[tot(x)-sum(n(x,k) for k in c) for x in w])
    for k in ("new_wait_min","new_wait_max"): show(tag+" priority "+k,[n(x,k)+n(x,"run_s") for x in w])
    print(tag,"waiting share",round(sum(n(x,"wait") for x in w)/sum(map(tot,w)),3))
d=[x for x in r if x["outcome"]=="pass"]; s=[x for x in d if x["unit_s"]]; six=[n(x,"run_s") for x in r if x["flag"]=="run-only"]
for k in ("unit_s","watchdog_s","footprint_s"): print(k,"median share",round(p([n(x,k)/n(x,"run_s") for x in s],.5),3),"median s",p([n(x,k) for x in s],.5))
print("rest share",round(p([1-(n(x,"unit_s")+n(x,"watchdog_s")+n(x,"footprint_s"))/n(x,"run_s") for x in s],.5),3))
for l in ("loaded","some","none","low"):
    v=[x for x in d if x["label"]==l]; u=[x for x in v if x["unit_s"]]; print(l,"n",len(v),"with steps",len(u))
    if v:
        show(l+" run",[n(x,"run_s") for x in v]); show(l+" unit per 1000",[round(1000*n(x,"unit_s")/n(x,"tests")) for x in u])
        for k in ("watchdog_s","footprint_s"): show(l+" "+k,[n(x,k) for x in u])
for a,b in ((0,2),(3,4),(5,99)):
    v=[n(x,"run_s") for x in d if a<=int(x["passes"])<=b]; print("passes",a,b,"n",len(v),[p(v,.5),p(v,.9)] if len(v)>=5 else sorted(v))
print("watchdog by start",[(x["start"][5:16],x["watchdog_s"]) for x in r if x["watchdog_s"]])
F=[(tot(x),tot(x)-n(x,"watchdog_s")-n(x,"footprint_s")) for x in d if x["wait"]]
show("(d) six waited 0, today",[a for a,b in F]+six); show("(d) six waited 0, after",[b for a,b in F]+[v-264 for v in six])
def can(m):
    need=min(math.ceil(.25*m),300); low=m-need; before=sum(a<m for a,b in F); k=sum(v<=low+270 and (need<=270 or v<m) for v in six)
    return before<=11 and sum(b<=low for a,b in F)+(k if need<=270 else min(k,11-before))>=12
print("(d) medians today at which some waits of the six reach 25% or 300 s",[m for m in range(1010,20000) if can(m)])
print("(d) p90 bar needs two of the six to have waited at least",max(b for a,b in F)+300-max(six))
for q in (.5,.9):
    A,B=zip(*F); bar=int(p(A,q))-min(300,math.ceil(.25*p(A,q))); need=math.ceil(q*len(F))-sum(b<=bar for b in B)
    late=sorted((int(tot(x)-n(x,"watchdog_s")-n(x,"footprint_s")),x["run"],x["wait"]) for x in d if x["wait"])
    print("(d) gap q",q,"after removal",int(p(B,q)),"bar needs",bar,[(run,"short",b-bar,"waited",w) for b,run,w in late if b>bar][:need])'
```

Merge figures and the `--full` side of (a1) and (a2):

```sh
python3 -I -c '
import re,math,csv,glob,os,collections as C,datetime as D
p=lambda v,f: sorted(v)[math.ceil(f*len(v))-1]
L=open(os.path.expanduser("~/.config/opencode/skills/noirpx-loop-v2/state/autoloop/run.log"),errors="replace")
P=r"(\S+) merge .*result=(\S+) .*checks_runs=([1-9]\d*) checks_seconds=(\d+) checks_queued_seconds=(\d+) "
M=[(a,b,int(c),int(d),int(e)) for a,b,c,d,e in (m.groups() for m in (re.match(P,l) for l in L) if m) if "2026-12-14T15:46"<=a<"2026-12-27"]
for since in ("2026-12-20","2026-12-14"):
    one=[x for x in M if x[2]==1 and x[0]>=since]; ok=[x for x in one if x[1]=="merged"]; base=[x[3] for x in ok]
    for name,v in (("wait",[x[4] for x in one]),("run",[x[3]-x[4] for x in ok]),("wait+run",base)): print(since,name,"n",len(v),p(v,.5),p(v,.9),max(v))
    print(since,"waiting share",round(sum(x[4] for x in ok)/sum(base),3))
t=open(glob.glob("Goals/*/*heavy-slot-quick-check-wait.md")[0]).read()
r=list(csv.DictReader(t.split("```csv quick-runs\n")[1].split("```")[0].splitlines()))
runs=[int(x["run_s"]) for x in r if x["run_s"]]
ep=lambda s: D.datetime.strptime(s,"%Y-%m-%dT%H:%M:%S%z").timestamp()
free=0; new=[]
for x in sorted(one,key=lambda x: ep(x[0])-x[3]):
    arrive=ep(x[0])-x[3]; free=max(arrive,free)+x[3]-x[4]
    if x[1]=="merged": new.append(round(free-arrive))
for f in (.5,.9):
    for name,v in (("cap 1",[x[3]+(p(runs,.9) if x[4] else 0) for x in ok]),("cap 2",[x[3]+(2*p(runs,.9) if x[4] else 0) for x in ok]),("one slot",new)): print(name,"p",f,p(base,f),"->",p(v,f),"growth",round(p(v,f)/p(base,f)-1,3))
    print("p",f,"one overtake grows merge by",round(p(runs,.5)/p(base,f),3),"break-even runs",round(.1*p(base,f)/p(runs,.5),2))
day=C.Counter()
for x in M:
    if x[0]>="2026-12-15": day[x[0][:10]]+=x[3]-x[4]
h=[v/3600 for v in day.values()]; F=sum(day.values())/len(day)
print("full slot-hours a day: days",len(h),"mean",round(sum(h)/len(h),1),"most",round(max(h),1),"over 24",sum(v>24 for v in h))
d=[x for x in r if x["outcome"]=="pass" and x["wait"]]
for k in ("new_wait_max","new_wait_min"):
    save=sum(int(x["wait"])-int(x[k]) for x in d)/len(d)
    print(k,"mean saving",round(save),"mean full growth at most",round((172800-F)/F*save/(sum(base)/len(base)),3))
print("quick runs a day at most",int((172800-F)/(sum(runs)/len(runs))))'
```

Share of goal-pass time spent queued:

```sh
python3 -I -c '
import json,os
L=open(os.path.expanduser("~/.config/opencode/skills/noirpx-loop-v2/state/autoloop/metrics.local.jsonl"),errors="replace")
g=[r for r in map(json.loads,L) if r.get("kind")=="goal" and "2026-12-14T15:46"<=r.get("started","")<"2026-12-27" and r.get("queued_seconds") is not None]
q=sum(r["queued_seconds"] for r in g); s=sum(r.get("seconds",0) for r in g); print("queued",q,"of",s,"share",round(q/s,3))'
```

### Merge summary

Analysis only: no code, script or check changed. Recorded quick checks waited a long time behind other runs, but
the kept logs do not show that any of the compared changes would help enough: no option passes. A smaller quick
set falls short on its direct saving alone; its effect on the queue, and every other option, cannot be settled.
Recording one line per slot grant (kind, arrival, grant, release) would settle priority, the reserved slot, the
smaller set's queue effect and most of the slot-per-step option; a third slot or fewer workers also needs a timed
trial.

Unverified: the per-run rows against the source logs, which get pruned (the test stage re-ran the commands on the
rows; code review recomputed most figures, not the one-slot replay, the 16% to 42% bound or the known-holder
counts); the log-only table; idle-machine run time; the statement that the unit runner starts one job per CPU core.

QA skipped: analysis-only goal under `tests-infra`, no app or presentation path touched; code review approved and
the test stage passed with command results for each acceptance criterion.
