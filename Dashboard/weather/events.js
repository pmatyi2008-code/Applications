$('#wx').addEventListener('click',e=>{
 e.stopPropagation();weatherSelectedDay=null;$('#weatherdialog').showModal();renderWeather();weather();
 if(!matchMedia('(prefers-reduced-motion: reduce)').matches)$('#weatherdialog').animate([{opacity:0,transform:'translateY(18px) scale(.98)'},{opacity:1,transform:'translateY(0) scale(1)'}],{duration:260,easing:'cubic-bezier(.2,.7,.2,1)'});
});
$('#weatherdialog').addEventListener('click',e=>e.stopPropagation());
$('#weatherclose').addEventListener('click',()=>$('#weatherdialog').close());
$('#weatherdialog').addEventListener('close',()=>$('#wx').focus());
$('#weatherrefresh').addEventListener('click',()=>weather(true));
$('#weatherbody').addEventListener('click',e=>{
 const day=e.target.closest('[data-weatherday]');if(day){weatherSelectedDay=day.dataset.weatherday;const scroll=$('#weatherbody').scrollTop;renderWeather();$('#weatherbody').scrollTop=scroll;$('#weatherbody').querySelector(`[data-weatherday="${weatherSelectedDay}"]`)?.focus({preventScroll:true});}
 else if(e.target.closest('#weathernext24')){weatherSelectedDay=null;const scroll=$('#weatherbody').scrollTop;renderWeather();$('#weatherbody').scrollTop=scroll;}
});
