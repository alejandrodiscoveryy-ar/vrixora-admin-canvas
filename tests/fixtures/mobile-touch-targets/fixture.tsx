import React,{useState} from 'react';
import {createRoot} from 'react-dom/client';
import {Switch} from '@/components/ui/switch';
import {AdminPeriodSelector} from '@/components/admin/AdminPeriodSelector';
import type {AdminDateRange,AdminPeriodKey} from '@/components/admin/admin-period';
import '@/styles.css';
function Test(){const [a,setA]=useState(false),[b,setB]=useState(false),[period,setPeriod]=useState<AdminPeriodKey>('custom'),[range,setRange]=useState<AdminDateRange>({from:'2026-12-01',to:'2026-12-31'});return <main className="p-3 space-y-3"><div className="flex items-center justify-between"><label htmlFor="a">Primer ajuste</label><Switch id="a" checked={a} onCheckedChange={setA}/></div><div className="flex items-center justify-between"><label htmlFor="b">Segundo ajuste</label><Switch id="b" checked={b} onCheckedChange={setB}/></div><Switch aria-label="Control con tamaño explícito" mobileTouchTarget={false} className="h-11 w-14"/><AdminPeriodSelector appearance="premium" value={period} range={range} onChange={(p,r)=>{setPeriod(p);setRange(r)}}/></main>}
createRoot(document.getElementById('root')!).render(<Test/>);
