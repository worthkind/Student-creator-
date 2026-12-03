export function freshScannerVersion(now=Date.now()) {
 const date=new Date(now).toUTCString().split(' ');
 return 'ClamAV 1.4.3/28000/'+date[0].slice(0,3)+' '+date[2]+' '+String(Number(date[1])).padStart(2,' ')+' '+date[4]+' '+date[3];
}
