export function parseTextPrice(value){
 if(typeof value!=='string'||!/^\d{1,8}(?:\.\d{1,2})?$/.test(value))throw Error('INVALID_PRICE');
 const [whole,fraction='']=value.split('.');const kobo=Number(whole)*100+Number(fraction.padEnd(2,'0'));
 if(!Number.isSafeInteger(kobo)||kobo>1000000000||kobo!==0&&kobo<20000)throw Error('INVALID_PRICE');
 return kobo;
}
export function formatTextPrice(value){
 if(!Number.isSafeInteger(value)||value<0||value>1000000000||value!==0&&value<20000)throw Error('INVALID_PRICE');
 return value===0?'Free':(value/100).toLocaleString('en-NG',{style:'currency',currency:'NGN'});
}
