const {test}=require('node:test');
const assert=require('node:assert/strict');
const {TrackVerseDatabase}=require('./database.cjs');
const {mergeSnapshot}=require('./merge-snapshot.cjs');

test('Dated priorities determine daily earnings and survive backup restore',()=>{
  const db=new TrackVerseDatabase(':memory:');
  try {
    db.save([{id:'h',name:'Read',category:'Learning',color:0,icon:0,created:'2026-12-01',weekdays:[1,2,3,4,5,6,7],checks:[],priority:'high',priorityHistory:{'2026-12-01':'medium','2026-12-08':'high'}}]);
    db.setCount('h','2026-12-07',1,new Date(2026,11,7));
    db.setCount('h','2026-12-08',1,new Date(2026,11,8));
    const habits=db.load();
    assert.deepEqual(habits[0].rewards,{'2026-12-07':20,'2026-12-08':30});
    db.restore({format:'trackverse',version:2,habits,months:[]});
    assert.deepEqual(db.load(),habits);
    assert.throws(()=>db.save([{...habits[0],priorityHistory:{'invalid':'high'}}]));
    assert.deepEqual(db.load(),habits);
  } finally {db.close();}
});

test('Repair spending conflicts cannot merge; identical purchases ignore key order',()=>{
  const base={habits:[{id:'h',repairs:{}}]};
  const a={'2026-12-01':'2026-12-02T00:00:00Z','2026-12-09':'2026-12-10T00:00:00Z'};
  const local={habits:[{id:'h',repairs:a}]};
  const remote={habits:[{id:'h',repairs:Object.fromEntries(Object.entries(a).reverse())}]};
  assert.deepEqual(mergeSnapshot(base,local,remote),local);
  remote.habits[0].repairs={'2026-12-03':'2026-12-04T00:00:00Z'};
  assert.equal(mergeSnapshot(base,local,remote),null);
});
