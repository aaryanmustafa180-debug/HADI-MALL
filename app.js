const KEY='moh-pos-fresh-v1';
const blank=()=>({products:[],suppliers:[],stock:[],sales:[],returns:[],book:[],nextBill:1,nextSku:10001});
let db=load(),cart=[];
let cloudSyncReady=false,cloudSaveTimer=null,cloudWriteQueue=Promise.resolve();
function load(){try{return {...blank(),...JSON.parse(localStorage.getItem(KEY)||'{}')}}catch{return blank()}}
function save(){localStorage.setItem(KEY,JSON.stringify(db));renderAll();scheduleCloudSave()}
function scheduleCloudSave(){
  if(!cloudSyncReady||!window.posSupabase)return;
  clearTimeout(cloudSaveTimer);
  cloudSaveTimer=setTimeout(()=>{
    cloudWriteQueue=cloudWriteQueue.then(async()=>{
      const {error}=await window.posSupabase.from('pos_cloud_data').upsert({id:'main',data:db,updated_at:new Date().toISOString()},{onConflict:'id'});
      if(error)toast('Cloud save failed: '+error.message);
      else localStorage.setItem('moh-pos-cloud-last-sync',new Date().toISOString());
    }).catch(error=>toast('Cloud save failed: '+(error.message||'Please check internet')));
  },700);
}
async function initCloudSync(){
  if(!window.posSupabase||cloudSyncReady)return;
  const {data,error}=await window.posSupabase.from('pos_cloud_data').select('data,updated_at').eq('id','main').maybeSingle();
  if(error){toast('Cloud load failed: '+error.message);return}
  const cloudData=data?.data?{...blank(),...data.data}:null;
  const localHasData=['products','suppliers','stock','sales','returns','book'].some(k=>Array.isArray(db[k])&&db[k].length>0);
  if(!cloudData){
    const {error:uploadError}=await window.posSupabase.from('pos_cloud_data').upsert({id:'main',data:db,updated_at:new Date().toISOString()},{onConflict:'id'});
    if(uploadError){toast('First cloud save failed: '+uploadError.message);return}
  }else{
    const different=JSON.stringify(db)!==JSON.stringify(cloudData);
    if(localHasData&&different){
      const useCloud=window.confirm('Cloud data already exists.\n\nPress OK to load cloud data onto this computer.\nPress Cancel to upload this computer data and replace the cloud copy.');
      if(useCloud)db=cloudData;
      else{
        const {error:uploadError}=await window.posSupabase.from('pos_cloud_data').upsert({id:'main',data:db,updated_at:new Date().toISOString()},{onConflict:'id'});
        if(uploadError){toast('Cloud upload failed: '+uploadError.message);return}
      }
    }else db=cloudData;
  }
  localStorage.setItem(KEY,JSON.stringify(db));
  localStorage.setItem('moh-pos-cloud-last-sync',new Date().toISOString());
  cloudSyncReady=true;
  renderAll();
  const status=document.querySelector('.side-foot');
  if(status)status.innerHTML='<span class="dot"></span> Cloud POS connected';
  toast('Cloud connected. POS data is synced.');
}
const money=n=>'Rs. '+Number(n||0).toLocaleString('en-PK',{minimumFractionDigits:2,maximumFractionDigits:2});
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function toast(s){let t=document.getElementById('toast');t.textContent=s;t.classList.add('show');setTimeout(()=>t.classList.remove('show'),2400)}
function table(headers,rows){if(!rows.length)return '<div class="empty">No records yet.</div>';return '<table><thead><tr>'+headers.map(x=>'<th>'+x+'</th>').join('')+'</tr></thead><tbody>'+rows.map(r=>'<tr>'+r.map(x=>'<td>'+x+'</td>').join('')+'</tr>').join('')+'</tbody></table>'}
function setPage(name){document.querySelectorAll('.page').forEach(x=>x.classList.remove('active'));document.getElementById('page-'+name).classList.add('active');document.querySelectorAll('.nav').forEach(x=>x.classList.toggle('active',x.dataset.page===name));document.getElementById('pageTitle').textContent=({pos:'POS Billing',stock:'Stock In / Supplier',history:'Billing History',returns:'Return Items',reports:'Monthly Stock & Profit Report',book:'Add Book',backup:'Data Backup & Restore'})[name]}
document.getElementById('nav').addEventListener('click',e=>{let b=e.target.closest('[data-page]');if(b)setPage(b.dataset.page)});
document.getElementById('today').textContent=new Date().toLocaleDateString();
function nextBill(){return 'HM-'+String(db.nextBill).padStart(5,'0')}
function renderProducts(){let q=document.getElementById('scanInput').value.trim().toLowerCase();let list=db.products.filter(p=>p.active!==false&&p.stock>0&&(!q||p.name.toLowerCase().includes(q)||p.barcode.toLowerCase()===q));document.getElementById('productCount').textContent=db.products.filter(p=>p.active!==false).length+' ITEMS';document.getElementById('productResults').className='product-results'+(list.length?'':' empty');document.getElementById('productResults').innerHTML=list.length?list.map(p=>'<button class="product-card" data-add="'+p.id+'">'+(p.image?'<img class="product-photo" src="'+p.image+'" alt="">':'<div class="product-photo-placeholder">NO IMAGE</div>')+'<b>'+esc(p.name)+'</b><small>'+esc(p.barcode)+' · Stock '+p.stock+'</small><strong>'+money(p.sale)+'</strong></button>').join(''):'No matching products with available stock.'}
function renderCart(){document.getElementById('billNo').textContent='Bill number: '+nextBill();document.getElementById('billItems').className='bill-items'+(cart.length?'':' empty');document.getElementById('billItems').innerHTML=cart.length?cart.map(x=>'<div class="bill-line"><div><b>'+esc(x.name)+'</b><small>'+money(x.sale)+' each</small></div><div class="qty-controls"><button data-minus="'+x.id+'">−</button><b>'+x.qty+'</b><button data-plus="'+x.id+'">+</button><b>'+money(x.sale*x.qty)+'</b></div></div>').join(''):'Bill is empty. Scan or select a product.';document.getElementById('billTotal').textContent=money(cart.reduce((s,x)=>s+x.sale*x.qty,0))}
document.getElementById('productResults').addEventListener('click',e=>{let b=e.target.closest('[data-add]');if(b)addToCart(b.dataset.add)});
function addToCart(id){let p=db.products.find(x=>x.id===id);if(!p)return;let c=cart.find(x=>x.id===id);if((c?.qty||0)>=p.stock)return toast('Not enough stock');if(c)c.qty++;else cart.push({id:p.id,name:p.name,barcode:p.barcode,sale:p.sale,qty:1});renderCart()}
document.getElementById('billItems').addEventListener('click',e=>{let m=e.target.closest('[data-minus]'),p=e.target.closest('[data-plus]');if(m){let c=cart.find(x=>x.id===m.dataset.minus);c.qty--;if(c.qty<=0)cart=cart.filter(x=>x!==c);renderCart()}if(p){let c=cart.find(x=>x.id===p.dataset.plus),item=db.products.find(x=>x.id===c.id);if(c.qty<item.stock)c.qty++;else toast('Not enough stock');renderCart()}});

let qrStream=null,qrTimer=null,qrDetector=null;
async function startQrScanner(){
  if(!('BarcodeDetector' in window))return toast('QR camera scan is not supported in this browser. Use a USB QR scanner or Chrome on HTTPS.');
  try{
    qrDetector=new BarcodeDetector({formats:['qr_code']});
    qrStream=await navigator.mediaDevices.getUserMedia({video:{facingMode:'environment'},audio:false});
    const video=document.getElementById('qrVideo');video.srcObject=qrStream;
    document.getElementById('qrScanner').hidden=false;await video.play();
    const scan=async()=>{if(!qrStream)return;try{const codes=await qrDetector.detect(video);if(codes.length){const value=codes[0].rawValue.trim();document.getElementById('scanInput').value=value;const p=db.products.find(x=>x.barcode.toLowerCase()===value.toLowerCase()&&x.active!==false);stopQrScanner();if(p){addToCart(p.id);toast('QR product added to bill')}else toast('QR scanned, but product was not found');return}}catch{}qrTimer=requestAnimationFrame(scan)};
    scan();
  }catch(err){stopQrScanner();toast('Camera permission needed for QR scanning')}
}
function stopQrScanner(){if(qrTimer)cancelAnimationFrame(qrTimer);qrTimer=null;if(qrStream){qrStream.getTracks().forEach(t=>t.stop());qrStream=null}const v=document.getElementById('qrVideo');if(v)v.srcObject=null;const box=document.getElementById('qrScanner');if(box)box.hidden=true}
document.getElementById('startQrScanner').addEventListener('click',startQrScanner);
document.getElementById('stopQrScanner').addEventListener('click',stopQrScanner);

document.getElementById('scanInput').addEventListener('input',renderProducts);document.getElementById('searchBtn').onclick=()=>{let v=document.getElementById('scanInput').value.trim().toLowerCase(),p=db.products.find(x=>x.barcode.toLowerCase()===v&&x.active!==false);if(p)addToCart(p.id);else renderProducts();document.getElementById('scanInput').focus()};document.getElementById('scanInput').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();document.getElementById('searchBtn').click()}});
document.getElementById('clearBill').onclick=()=>{cart=[];renderCart()};
function printSale(s){
  const lines=s.items.map(x=>'<tr><td>'+esc(x.name)+'</td><td>'+x.qty+'</td><td>'+money(x.sale*x.qty)+'</td></tr>').join('');
  const qr='https://api.qrserver.com/v1/create-qr-code/?size=110x110&data='+encodeURIComponent(location.origin+location.pathname.replace(/[^/]*$/,'')+'review.html?review='+s.bill);
  const frame=document.createElement('iframe');
  frame.style.cssText='position:fixed;right:0;bottom:0;width:1px;height:1px;border:0;opacity:0;';
  document.body.appendChild(frame);
  const w=frame.contentWindow;
  w.document.open();
  w.document.write(`<!doctype html><html><head><meta charset="utf-8"><title>${esc(s.bill)}</title><style>
*{box-sizing:border-box}
@page{size:80mm auto;margin:4mm}
body{margin:0;padding:0;background:#fff;color:#111;font:12px/1.45 Arial,Helvetica,sans-serif}
.receipt{width:72mm;margin:0 auto;padding:5mm 3mm;border:1px solid #222;border-radius:3mm}
.receipt-brand{display:flex;justify-content:center;align-items:center;gap:8px;margin-bottom:5px}
.receipt-mark{width:38px;height:38px;background:#111;color:#fff;border:2px solid #111;border-radius:11px;display:grid;place-items:center;font-size:25px;font-weight:900}
.receipt-brand h2{text-align:left;margin:0;font-size:19px;line-height:1.1;letter-spacing:1px;font-weight:900}
.receipt-tag{text-align:center;font-size:9px;letter-spacing:2px;font-weight:700;margin:3px 0 8px}
p{text-align:center;margin:5px 0}
.receipt-contact{font-size:11px;font-weight:700}
.receipt-meta{margin:9px 0;padding:7px 0;border-top:1px dashed #777;border-bottom:1px dashed #777;text-align:left;font-size:10px}
.receipt-meta p{text-align:left;margin:3px 0}
table{width:100%;border-collapse:collapse;margin:12px 0 8px}
thead th{font-size:9px;text-transform:uppercase;letter-spacing:.6px;text-align:left;padding:5px 2px;border-bottom:1.5px solid #111}
thead th:last-child,tbody td:last-child{text-align:right}
tbody td{padding:7px 2px;border-bottom:1px dotted #aaa;font-size:11px}
tbody td:nth-child(2){text-align:center;width:30px}
.total{margin-top:9px;padding:10px 7px;background:#111;color:#fff;text-align:right;font-weight:800;font-size:17px;border-radius:2mm;letter-spacing:.3px}
.payment{font-size:11px;font-weight:700;margin:9px 0}
.qr{text-align:center;margin:12px 0 5px;padding-top:9px;border-top:1px dashed #777}
.qr img{width:92px;height:92px;image-rendering:auto}
.qr p{font-size:10px;font-weight:700}
.thanks{text-align:center;font-weight:900;font-size:12px;margin-top:11px;letter-spacing:.5px}
.receipt-foot{text-align:center;font-size:9px;color:#444;margin-top:4px}
@media print{body{padding:0}.receipt{border:1px solid #222;box-shadow:none;margin:0 auto}}
</style></head><body><div class="receipt"><div class="receipt-brand"><div class="receipt-mark">H</div><h2>MALL OF HADI</h2></div><p class="receipt-tag">GREAT FINDS, GREAT PRICES</p><p class="receipt-contact">03159548192</p><div class="receipt-meta"><p><b>Bill:</b> ${esc(s.bill)}</p><p><b>Date:</b> ${esc(new Date(s.date).toLocaleString())}</p><p><b>Customer:</b> ${esc(s.customer||'Walk-in')}</p><p><b>Phone:</b> ${esc(s.phone||'-')}</p></div><table><thead><tr><th>Item</th><th>Qty</th><th>Amount</th></tr></thead><tbody>${lines}</tbody></table><p class="total">TOTAL: ${money(s.total)}</p><p class="payment">Payment: ${esc(s.payment)}</p><div class="qr"><img src="${qr}"><p>Share your review</p></div><p class="thanks">THANK YOU FOR SHOPPING!</p><p class="receipt-foot">Please visit us again · MALL OF HADI</p></div><script>window.onload=()=>window.print()<\/script></body></html>`);
  w.document.close();
  w.addEventListener('afterprint',()=>frame.remove(),{once:true});
  setTimeout(()=>{if(frame.isConnected)frame.remove()},60000);
}
document.getElementById('completeSale').onclick=()=>{if(!cart.length)return toast('Bill is empty');for(let c of cart){let p=db.products.find(x=>x.id===c.id);if(!p||p.stock<c.qty)return toast('Stock changed. Check bill again')}let s={bill:nextBill(),date:new Date().toISOString(),customer:document.getElementById('customerName').value.trim(),phone:document.getElementById('customerPhone').value.trim(),payment:document.getElementById('paymentMethod').value,items:cart.map(x=>({...x,cost:db.products.find(p=>p.id===x.id)?.cost||0})),total:cart.reduce((n,x)=>n+x.sale*x.qty,0)};s.items.forEach(x=>db.products.find(p=>p.id===x.id).stock-=x.qty);db.sales.unshift(s);db.nextBill++;cart=[];save();renderCart();document.getElementById('customerName').value='';document.getElementById('customerPhone').value='';printSale(s);toast('Sale saved and stock updated')};
function productQr(p){const url='https://api.qrserver.com/v1/create-qr-code/?size=260x260&data='+encodeURIComponent(p.barcode);const w=window.open('','_blank','width=360,height=460');if(!w)return toast('Allow pop-ups to show product QR');w.document.write('<html><head><title>Product QR</title><style>body{font:16px Arial;text-align:center;padding:24px}img{width:240px;height:240px}h2{margin:8px}</style></head><body><h2>MALL OF HADI</h2><b>'+esc(p.name)+'</b><p>'+esc(p.barcode)+'</p><img src="'+url+'"><p>Scan to identify product</p><script>window.onload=()=>window.print()<\\/script></body></html>');w.document.close()}
function renderStock(){document.getElementById('supplierSelect').innerHTML='<option value="">Select supplier</option>'+db.suppliers.map(s=>'<option value="'+s.id+'">'+esc(s.name)+'</option>').join('');document.getElementById('supplierList').innerHTML=db.suppliers.map(s=>'<div><b>'+esc(s.name)+'</b> <small>'+esc(s.phone||'')+'</small></div>').join('')||'<div class="empty">No suppliers added.</div>';document.getElementById('stockHistory').innerHTML=table(['Date','Product','Supplier','Qty','Product amount','Delivery','Total','Per piece'],db.stock.map(s=>[new Date(s.date).toLocaleDateString(),esc(s.name),esc(s.supplier),s.qty,money(s.amount),money(s.delivery),money(s.total),money(s.piece)]));document.getElementById('inventoryTable').innerHTML=table(['Image','Product','Barcode','Sale price','Purchase cost / pc','Stock','Status','Action'],db.products.map(p=>[p.image?'<img class="inventory-photo" src="'+p.image+'" alt="">':'—',esc(p.name),esc(p.barcode),money(p.sale),money(p.cost),p.stock,p.active===false?'Archived':'Active','<button class="secondary" data-edit-product="'+p.id+'">Edit</button> <button class="secondary" data-product-qr="'+p.id+'">QR</button>']))}
document.getElementById('inventoryTable').addEventListener('click',e=>{let q=e.target.closest('[data-product-qr]');if(q){let item=db.products.find(x=>x.id===q.dataset.productQr);if(item)productQr(item);return}let b=e.target.closest('[data-edit-product]');if(!b)return;let p=db.products.find(x=>x.id===b.dataset.editProduct);if(!p)return;let name=prompt('Product name:',p.name);if(name===null)return;name=name.trim();if(!name)return toast('Product name cannot be empty');let barcode=prompt('Product number / barcode:',p.barcode);if(barcode===null)return;barcode=barcode.trim();if(!barcode)return toast('Barcode cannot be empty');if(db.products.some(x=>x.id!==p.id&&x.barcode.toLowerCase()===barcode.toLowerCase()))return toast('This barcode is already used');let sale=prompt('Sale price (Rs.):',p.sale);if(sale===null)return;sale=Number(sale);if(!Number.isFinite(sale)||sale<0)return toast('Enter a valid sale price');p.name=name;p.barcode=barcode;p.sale=sale;save();toast('Product details updated')});
function calcPurchase(){let q=+document.getElementById('pQty').value||0,a=+document.getElementById('pAmount').value||0,d=+document.getElementById('pDelivery').value||0;document.getElementById('purchaseTotal').textContent=money(a+d);document.getElementById('pieceCost').textContent=money(q?(a+d)/q:0)}
['pQty','pAmount','pDelivery'].forEach(id=>document.getElementById(id).addEventListener('input',calcPurchase));
document.getElementById('supplierForm').onsubmit=e=>{e.preventDefault();db.suppliers.push({id:crypto.randomUUID(),name:document.getElementById('supplierName').value.trim(),phone:document.getElementById('supplierPhone').value.trim()});e.target.reset();save();toast('Supplier added')};
document.getElementById('stockForm').onsubmit=async e=>{e.preventDefault();let name=document.getElementById('pName').value.trim(),barcode=document.getElementById('pBarcode').value.trim()||'HM-'+db.nextSku++,qty=+document.getElementById('pQty').value,amount=+document.getElementById('pAmount').value,delivery=+document.getElementById('pDelivery').value||0,sup=db.suppliers.find(x=>x.id===document.getElementById('supplierSelect').value),p=db.products.find(x=>x.barcode===barcode),file=document.getElementById('pImage').files[0],image=p?.image||'';if(qty<=0||amount<0||delivery<0)return toast('Enter valid purchase values');if(file){if(!file.type.startsWith('image/'))return toast('Please choose an image file');if(file.size>1024*1024)return toast('Image must be 1 MB or smaller');try{image=await new Promise((resolve,reject)=>{let reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=reject;reader.readAsDataURL(file)})}catch{return toast('Could not read product image')}}if(p){let newQty=p.stock+qty;p.cost=((p.cost*p.stock)+(amount+delivery))/newQty;p.stock=newQty;p.sale=+document.getElementById('pSale').value;p.name=name;if(image)p.image=image}else{p={id:crypto.randomUUID(),name,barcode,sale:+document.getElementById('pSale').value,stock:qty,cost:(amount+delivery)/qty,active:true,image};db.products.push(p)}db.stock.unshift({id:crypto.randomUUID(),date:new Date().toISOString(),productId:p.id,name,barcode,supplier:sup?.name||'Not specified',file:document.getElementById('supplierFile').value,qty,amount,delivery,total:amount+delivery,piece:(amount+delivery)/qty});e.target.reset();document.getElementById('pDelivery').value=0;calcPurchase();save();toast('Stock In saved')};
function renderHistory(){document.getElementById('billingHistory').innerHTML=table(['Bill','Date','Customer','Phone','Items','Payment','Total'],db.sales.map(s=>[esc(s.bill),new Date(s.date).toLocaleString(),esc(s.customer||'Walk-in'),esc(s.phone||'-'),s.items.reduce((a,x)=>a+x.qty,0),esc(s.payment),money(s.total)]))}
document.getElementById('returnBill').addEventListener('change',()=>{let s=db.sales.find(x=>x.bill.toLowerCase()===document.getElementById('returnBill').value.trim().toLowerCase());document.getElementById('returnProduct').innerHTML='<option value="">Select product</option>'+(s?s.items.map(x=>'<option value="'+x.id+'">'+esc(x.name)+' (sold '+x.qty+')</option>').join(''):'');});

let returnQrStream=null,returnQrFrame=null;
async function startReturnQrScanner(){
 if(!('BarcodeDetector' in window))return toast('QR camera scan is not supported here. Use USB QR scanner in the scan field.');
 try{
  const detector=new BarcodeDetector({formats:['qr_code']});
  returnQrStream=await navigator.mediaDevices.getUserMedia({video:{facingMode:'environment'},audio:false});
  const video=document.getElementById('returnQrVideo');video.srcObject=returnQrStream;
  document.getElementById('returnQrScanner').hidden=false;await video.play();
  const scan=async()=>{if(!returnQrStream)return;try{const found=await detector.detect(video);if(found.length){const code=found[0].rawValue.trim();document.getElementById('returnQrValue').value=code;stopReturnQrScanner();selectReturnProductByCode(code);return}}catch{}returnQrFrame=requestAnimationFrame(scan)};
  scan();
 }catch{stopReturnQrScanner();toast('Camera permission needed for QR scanning')}
}
function stopReturnQrScanner(){if(returnQrFrame)cancelAnimationFrame(returnQrFrame);returnQrFrame=null;if(returnQrStream){returnQrStream.getTracks().forEach(t=>t.stop());returnQrStream=null}const v=document.getElementById('returnQrVideo');if(v)v.srcObject=null;const box=document.getElementById('returnQrScanner');if(box)box.hidden=true}
function selectReturnProductByCode(code){
 const bill=document.getElementById('returnBill').value.trim().toLowerCase();
 const sale=db.sales.find(s=>s.bill.toLowerCase()===bill);
 if(!sale){toast('Pehle bill number enter karein');return}
 const item=sale.items.find(x=>(x.barcode||'').toLowerCase()===code.toLowerCase());
 if(!item){toast('Yeh product is bill mein nahi mila');return}
 document.getElementById('returnProduct').value=item.id;
 toast('Return product selected: '+item.name);
}
document.getElementById('returnScanBtn').addEventListener('click',startReturnQrScanner);
document.getElementById('returnStopQr').addEventListener('click',stopReturnQrScanner);
document.getElementById('returnQrValue').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();selectReturnProductByCode(e.target.value.trim())}});
document.getElementById('returnForm').onsubmit=e=>{e.preventDefault();let s=db.sales.find(x=>x.bill.toLowerCase()===document.getElementById('returnBill').value.trim().toLowerCase()),item=s?.items.find(x=>x.id===document.getElementById('returnProduct').value);let q=+document.getElementById('returnQty').value;if(!item||q<1)return toast('Select a valid bill item');let already=db.returns.filter(r=>r.bill===s.bill&&r.productId===item.id).reduce((a,r)=>a+r.qty,0);if(q>item.qty-already)return toast('Return quantity exceeds remaining sold quantity');let p=db.products.find(x=>x.id===item.id);if(p)p.stock+=q;db.returns.unshift({date:new Date().toISOString(),bill:s.bill,productId:item.id,name:item.name,qty:q,amount:q*item.sale});document.getElementById('returnMessage').textContent='Return saved. Stock restored.';e.target.reset();document.getElementById('returnProduct').innerHTML='<option value="">Select bill first</option>';save();toast('Return completed')};
function renderReturns(){document.getElementById('returnHistory').innerHTML=table(['Date','Bill','Product','Qty','Value'],db.returns.map(r=>[new Date(r.date).toLocaleDateString(),esc(r.bill),esc(r.name),r.qty,money(r.amount)]))}
function renderReport(){let sel=document.getElementById('reportMonth'),v=sel.value||new Date().toISOString().slice(0,7);if(!sel.options.length){for(let i=0;i<18;i++){let d=new Date();d.setMonth(d.getMonth()-i);let val=d.toISOString().slice(0,7);sel.add(new Option(d.toLocaleString(undefined,{month:'long',year:'numeric'}),val))}v=sel.value}let inMonth=d=>String(d).slice(0,7)===v,stocks=db.stock.filter(x=>inMonth(x.date)),sales=db.sales.filter(x=>inMonth(x.date)),returns=db.returns.filter(x=>inMonth(x.date));let purchases=stocks.reduce((a,x)=>a+x.total,0),sold=sales.reduce((a,s)=>a+s.items.reduce((n,x)=>n+x.qty,0),0),revenue=sales.reduce((a,s)=>a+s.total,0)-returns.reduce((a,r)=>a+r.amount,0),cost= sales.reduce((a,s)=>a+s.items.reduce((n,x)=>n+x.qty*(x.cost||0),0),0);document.getElementById('reportCards').innerHTML=[['Total Purchase',money(purchases)],['Sold Items',sold],['Sales Revenue',money(revenue)],['Estimated Gross Profit',money(revenue-cost)]].map(x=>'<div class="stat"><small>'+x[0]+'</small><b>'+x[1]+'</b></div>').join('');document.getElementById('reportDetails').innerHTML=table(['Month','Stock In records','Bills','Returns','Net revenue'],[[v,stocks.length,sales.length,returns.length,money(revenue)]])}
document.getElementById('refreshReport').onclick=renderReport;document.getElementById('reportMonth').onchange=renderReport;
document.getElementById('bookForm').onsubmit=e=>{e.preventDefault();db.book.unshift({date:new Date().toISOString(),type:document.getElementById('bookType').value,desc:document.getElementById('bookDesc').value.trim(),amount:+document.getElementById('bookAmount').value});e.target.reset();save();toast('Cashbook entry saved')};
function renderBook(){let inc=db.book.filter(x=>x.type==='Cash In').reduce((a,x)=>a+x.amount,0),out=db.book.filter(x=>x.type==='Cash Out').reduce((a,x)=>a+x.amount,0);document.getElementById('cashSummary').innerHTML='<span>Total Cash In</span><b>'+money(inc)+'</b><span>Total Cash Out</span><b>'+money(out)+'</b><span>Net Cashbook Balance</span><b>'+money(inc-out)+'</b>';document.getElementById('bookHistory').innerHTML=table(['Date','Type','Description','Amount'],db.book.map(x=>[new Date(x.date).toLocaleString(),esc(x.type),esc(x.desc),money(x.amount)]))}
function renderAll(){renderProducts();renderStock();renderHistory();renderReturns();renderReport();renderBook();renderCart()}
renderAll();
if(window.posSupabase)initCloudSync();
else window.addEventListener('pos-cloud-ready',initCloudSync,{once:true});
