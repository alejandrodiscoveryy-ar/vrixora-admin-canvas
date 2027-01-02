import type { ReactNode } from 'react';
const user={id:'fixture-owner',name:'Operador de prueba con nombre largo',email:'fixture@example.invalid',avatarUrl:null};
export const useSupabaseAuth=()=>({user:location.pathname==='/admin/login'?null:user,loading:false,signInWithGoogle:async()=>{throw Error('Fixture: no external authentication');},signOut:async()=>{throw Error('Fixture: no external authentication');}});
export const SupabaseAuthProvider=({children}:{children:ReactNode})=>children;
