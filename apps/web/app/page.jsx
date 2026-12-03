import FeedExperience from './FeedExperience.jsx';
import {toFeedPreview} from '../lib/feed-preview.mjs';
import {getLocalPublicCourses,getLocalCourseLessons,getLocalPublicInstitutions,isLocalMode} from '../lib/local-public.mjs';
import HostedDiscovery from './HostedDiscovery.jsx';
export const dynamic='force-dynamic';
export const metadata={title:'Home | Student Creators'};
export default async function Home({searchParams}){
 let courses=[],institutions=[],posts=[],ready=true;
 const local=isLocalMode();
 if(!local)return <main id="main" className="creator-main modern-home creator-home hosted-home"><div className="feed-column"><h1 className="visually-hidden">Creator feed</h1><HostedDiscovery params={(await searchParams)||{}}/></div></main>;
 try{
  courses=getLocalPublicCourses().slice(0,80);
  institutions=getLocalPublicInstitutions();
  const bySchool=new Map(institutions.map(item=>[item.id,item.name]));
  posts=courses.flatMap(course=>getLocalCourseLessons(course.id).map(item=>toFeedPreview(item,course,bySchool.get(course.institutionId)||'Campus creator'))).sort((a,b)=>String(b.publishedAt||b.createdAt).localeCompare(String(a.publishedAt||a.createdAt))).slice(0,60);
 }catch{ready=false;}
 return <main id="main" className="creator-main modern-home creator-home">
  <div className="feed-column">
   <h1 className="visually-hidden">Creator feed</h1>
   <FeedExperience posts={posts} ready={ready}/>
  </div>
 </main>;
}
