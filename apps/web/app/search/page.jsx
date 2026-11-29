
import Link from 'next/link';
import HostedDiscovery from '../HostedDiscovery.jsx';
import {searchCategory,searchPublicDirectory} from '../../lib/public-directory-search.mjs';
import {isLocalMode,getLocalPublicInstitutions,searchLocalPublishedLessons} from '../../lib/local-public.mjs';
export const dynamic='force-dynamic';
export const metadata={title:'Search | Student Creators'};
export default async function SearchPage({searchParams}){
 const params=(await searchParams)||{};
 if(!isLocalMode()){
  const category=searchCategory(params.category),q=typeof params.q==='string'?params.q.slice(0,80):'',courseId=typeof params.courseId==='string'?params.courseId:'';
  const contentSearch=['all','video','short'].includes(category);
  let directory=[],error='';
  if(!contentSearch)try{directory=await searchPublicDirectory({category,q});}catch(e){error=e.message==='INVALID_DISCOVERY_FILTER'?'Enter a valid search.':'Search is temporarily unavailable.';}
  function categoryHref(key){const query=new URLSearchParams();if(q)query.set('q',q);if(['all','video','short'].includes(key)&&courseId)query.set('courseId',courseId);if(key!=='all')query.set('category',key);return '/search?'+query;}
  return <main id="main" className="creator-main modern-home hosted-home viewer-search-page"><div className="feed-column"><Link className="viewer-back watch-back" href="/"><span aria-hidden="true">←</span> Search results</Link><h1 className="visually-hidden">Search Student Creators</h1><form className="viewer-search-form" action="/search" method="GET"><label className="visually-hidden" htmlFor="viewer-search-query">Search published content</label><svg aria-hidden="true" viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="1.7"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/></svg><input key={q} id="viewer-search-query" type="search" name="q" defaultValue={q} placeholder="Search Student Creators" maxLength={80}/>{category!=='all'&&<input type="hidden" name="category" value={category}/>} {contentSearch&&courseId&&<input type="hidden" name="courseId" value={courseId}/>}<button type="submit">Search</button></form>
  <nav className="feed-tabs public-feed-tabs viewer-search-categories" aria-label="Search categories">{[['all','All'],['video','Videos'],['short','Shorts'],['creators','Creators'],['communities','Communities']].map(([key,label])=><Link href={categoryHref(key)} key={key} aria-current={category===key?'page':undefined}>{label}</Link>)}</nav>
  {contentSearch?<HostedDiscovery params={params} format={category==='all'?'':category} search/>:<section className="viewer-directory-results" aria-label={category==='creators'?'Creator results':'Community results'}>{error?<p role="alert">{error}</p>:!q?<p className="hint">Search by {category==='creators'?'creator name or handle':'course name or code'}.</p>:directory.length===0?<p className="hint" role="status">No matching {category} found.</p>:<><ul className="community-preview-list">{directory.map(item=><li key={item.id}><Link className="community-preview-item" href={(category==='creators'?'/creators/':'/communities/')+item.id}><span className="community-preview-symbol" aria-hidden="true">{category==='creators'?item.title.charAt(0).toUpperCase():'#'}</span><span className="community-preview-copy"><strong>{item.title}</strong><small>{item.subtitle}</small></span><span aria-hidden="true">›</span></Link></li>)}</ul>{directory.length===50&&<p className="hint">Showing up to 50 results. Refine your search to find more.</p>}</>}</section>}
  </div></main>;
 }
 const q=typeof params.q==='string'?params.q.trim():'';
 const institutionId=typeof params.institutionId==='string'?params.institutionId:'';
 const courseId=typeof params.courseId==='string'?params.courseId:'';
 const topicId=typeof params.topicId==='string'?params.topicId:'';
 let schools=[],results=[],error='';
 try{
   schools=getLocalPublicInstitutions();
   if(q)results=searchLocalPublishedLessons({q,institutionId:institutionId||null,courseId:courseId||null,topicId:topicId||null});
 }catch(e){error=['INVALID_SEARCH','INVALID_SEARCH_FILTER','INVALID_SEARCH_LIMIT'].includes(e?.code)?'Invalid search or mismatched filters. Enter 2–80 characters.':'Search is temporarily unavailable. Please try again.';}
 return <main id="main" className="main creator-search-page">
  <header className="hero compact"><h1>Search results</h1><p className="intro">Stories, skills, entertainment and original work from student creators.</p></header>
  {q&&schools.length>0&&<form className="creator-search-filters" action="/search" method="GET"><input type="hidden" name="q" value={q}/>{courseId&&<input type="hidden" name="courseId" value={courseId}/>} {topicId&&<input type="hidden" name="topicId" value={topicId}/>}<label htmlFor="search-school">Campus</label><select id="search-school" name="institutionId" defaultValue={institutionId}><option value="">All campuses</option>{schools.map(school=><option key={school.id} value={school.id}>{school.name}</option>)}</select><button className="quiet-button" type="submit">Apply filter</button></form>}
  {error?<p role="alert" className="status">{error}</p>:!q?<p role="status" className="status">Use Search in the header to find creator content.</p>:<section aria-labelledby="results-title" className="course-section"><h2 id="results-title">{results.length} result{results.length===1?'':'s'} for “{q}”</h2>
   {results.length===0?<p className="status">No matching content yet. Try another search or campus.</p>:<ul className="lesson-list">{results.map(item=><li key={item.id} className="lesson"><p className="code">{item.institutionName}{item.hasVideo?' · Video':''}</p><h3><Link href={'/lessons/'+item.id}>{item.title}</Link></h3><p>{item.previewText||item.description}</p></li>)}</ul>}</section>}
 </main>;
}
