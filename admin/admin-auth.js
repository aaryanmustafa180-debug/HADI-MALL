(async function(){
 const client=window.supabase?.createClient?.('https://xvstkjwortwsxuwmcnzw.supabase.co','sb_publishable_4ZiQsI0r5hvKnsC9eBCFYg_nwmSyD4L',{auth:{storageKey:'hadi-mall-admin-auth',persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 if(!client){location.replace('login.html');return;}
 const {data:{session},error:sessionError}=await client.auth.getSession();
 if(sessionError||!session){location.replace('login.html');return;}
 const {data,error}=await client.rpc('is_admin');
 if(error||data!==true){await client.auth.signOut();location.replace('login.html');return;}
 document.documentElement.classList.add('admin-authenticated');
 const btn=document.getElementById('adminLogout');
 if(btn)btn.addEventListener('click',async()=>{await client.auth.signOut();location.replace('login.html');});
})();