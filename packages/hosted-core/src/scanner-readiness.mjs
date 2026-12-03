export const SCANNER_MAX_SIGNATURE_AGE_MS=48*60*60*1000;
const months=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
const weekdays=['Sun','Mon','Tue','Wed','Thu','Fri','Sat'];
const format=/^ClamAV [0-9]+\.[0-9]+\.[A-Za-z0-9._+-]+\/([1-9][0-9]{0,9})\/(Sun|Mon|Tue|Wed|Thu|Fri|Sat) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) {1,2}([1-9]|[12][0-9]|3[01]) ([01][0-9]|2[0-3]):([0-5][0-9]):([0-5][0-9]) ([1-9][0-9]{3})$/;
export function readScannerReadiness(version,{now=Date.now(),maxAgeMs=SCANNER_MAX_SIGNATURE_AGE_MS}={}) {
 const invalid={ready:false,state:'invalid'};
 if(!Number.isSafeInteger(now)||now<0||!Number.isSafeInteger(maxAgeMs)||maxAgeMs<1000||maxAgeMs>604800000||typeof version!=='string'||version.length>120)return invalid;
 const fields=format.exec(version);
 if(!fields||Number(fields[1])>4294967295)return invalid;
 const [,databaseVersion,weekday,month,day,hour,minute,second,year]=fields;
 const loadedAt=Date.UTC(Number(year),months.indexOf(month),Number(day),Number(hour),Number(minute),Number(second));
 const date=new Date(loadedAt);
 if(!databaseVersion||date.getUTCFullYear()!==Number(year)||date.getUTCMonth()!==months.indexOf(month)||date.getUTCDate()!==Number(day)||weekdays[date.getUTCDay()]!==weekday)return invalid;
 const age=now-loadedAt;
 if(age<0)return {ready:false,state:'future'};
 return {ready:age<=maxAgeMs,state:age<=maxAgeMs?'current':'stale',signatureAgeMs:age};
}
export function requireFreshScannerVersion(version,options) {
 if(!readScannerReadiness(version,options).ready)throw Error('SCANNER_SIGNATURES_UNAVAILABLE');
 return version;
}
