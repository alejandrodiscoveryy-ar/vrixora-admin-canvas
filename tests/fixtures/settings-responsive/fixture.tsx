import React from 'react';
import {createRoot} from 'react-dom/client';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import '@/styles.css';
const id='fixture';const section=location.pathname.split('/').pop();
const components={configuracion:()=>import('@/features/admin/ConfiguracionSection'),empleados:()=>import('@/features/admin/EmpleadosSection'),comunicados:()=>import('@/features/admin/ComunicadosSection'),integraciones:()=>import('@/features/admin/IntegracionesSection'),auditoria:()=>import('@/features/admin/AuditoriaSection'),comercial:()=>import('@/features/admin/ComercialSection'),trabajos:()=>import('@/features/admin/MarketplaceConfigurationWorkspace')};
const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
const {default:Component}=await components[section as keyof typeof components]();
createRoot(document.getElementById('root')!).render(<QueryClientProvider client={client}><main className="min-w-0 max-w-full p-3 sm:p-5"><Component projectId={id} premium canManageSettings canManageMarketplace canManagePayments canManageTerritory onOpenJob={()=>{}} /></main></QueryClientProvider>);
