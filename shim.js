
(function(){
  function api(o){
    try{
      var x=new XMLHttpRequest();
      x.open('POST','/__api',false);
      x.setRequestHeader('Content-Type','application/json');
      x.send(JSON.stringify(o));
      return JSON.parse(x.responseText).v;
    }catch(e){ return null; }
  }
  window.HTMLStudio={
    save:function(p,c){ return !!api({op:'save',p:p,c:c}); },
    load:function(p){ return api({op:'load',p:p})||''; },
    remove:function(p){ api({op:'remove',p:p}); },
    mkdir:function(p){ return !!api({op:'mkdir',p:p}); },
    rename:function(a,b){ return !!api({op:'rename',a:a,b:b}); },
    exists:function(p){ return !!api({op:'exists',p:p}); },
    setCur:function(p){ api({op:'setCur',p:p}); },
    getCur:function(){ return api({op:'getCur'})||'index.html'; },
    listTree:function(){ return JSON.stringify(api({op:'listTree'})||[]); },
    run:function(p){
      var f=document.getElementById('frame'), v=document.getElementById('preview');
      if(f&&v){ f.src='/__files/'+encodeURI(p); v.classList.add('on'); }
    },
    exportCode:function(p,c){ api({op:'clipboard',c:c}); },
    toast:function(t){}, exitPreview:function(){}
  };
  document.addEventListener('DOMContentLoaded',function(){
    var b=document.getElementById('pBack');
    if(b){ b.style.opacity='.72'; b.style.width='40px'; b.style.height='40px'; }
    if(b) b.addEventListener('click',function(){
      var f=document.getElementById('frame'); if(f) f.src='about:blank';
    });
  });
})();
