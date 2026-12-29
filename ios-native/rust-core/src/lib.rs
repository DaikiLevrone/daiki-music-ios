
#![allow(dead_code)]
mod model;mod jam;mod ui;mod clock;
use std::{collections::{HashMap,HashSet},ffi::{CStr,CString,c_char},time::{Duration,Instant}};
use serde::{Deserialize,Serialize};
use serde_json::Value;
use ui::queue::{Entry,Queue,Repeat};
use model::{Link,Track};
#[derive(Clone,Serialize,Deserialize)]
struct MobileEntry{token:String,track:Value,queued:bool}
#[derive(Serialize,Deserialize)]
#[serde(rename_all="camelCase")]
struct State{entries:Vec<MobileEntry>,index:Option<usize>,unshuffled:Option<Vec<String>>,played:Vec<String>,repeat_mode:u8,autoplay:bool,position:f64}
#[derive(Deserialize)]
#[serde(rename_all="camelCase")]
struct Request{state:State,op:String,new_entries:Option<Vec<MobileEntry>>,index:Option<usize>,shuffle:Option<bool>,next:Option<bool>,offsets:Option<Vec<usize>>,destination:Option<usize>}
#[derive(Serialize)]
struct Response{state:State,changed:bool}
fn native(e:&MobileEntry)->Entry{
 let name=|key:&str|e.track.get(key).and_then(Value::as_str).unwrap_or("").to_owned();
 let artist=name("artist");let album=name("album");
 Entry{track:Track{id:e.token.clone(), title:name("title"),artists:if artist.is_empty(){vec![]}else{vec![Link{name:artist,id:None}]},album:if album.is_empty(){None}else{Some(Link{name:album,id:None})},duration:e.track.get("duration").and_then(Value::as_f64).map(|d|d as u32),..Default::default()},queued:e.queued,..Default::default()}
}
fn apply(req:Request)->Option<Response>{
 let Request{mut state,op,new_entries,index,shuffle,next,offsets,destination}=req;
 let repeat=match state.repeat_mode{1=>Repeat::One,2=>Repeat::All,_=>Repeat::Off};
 let native_entries=state.entries.iter().map(native).collect();
 let mut data:HashMap<String,MobileEntry>=state.entries.drain(..).map(|e|(e.token.clone(),e)).collect();
 let mut q=Queue::mobile_restore(native_entries,state.index,state.unshuffled.take(),state.played.drain(..).collect(),repeat);
 let fresh:Vec<Entry>=new_entries.unwrap_or_default().into_iter().map(|e|{let n=native(&e);data.insert(e.token.clone(),e);n}).collect();
 let mut reset=false;
 let changed=match op.as_str(){
 "start"=>{let i=index?;if i>=fresh.len(){return None}let result=q.replace(fresh,i,None); if result&&shuffle.unwrap_or(false){q.toggle_shuffle_with_history(true)} reset=result;result},
 "jump"=>{let i=index?;if i>=q.entries.len(){false}else{q.index=Some(i);reset=true;true}},
 "advance"=>{let r=q.advance();reset=r;r},
 "back"=>{let r=q.back();reset=r;r},
 "add"=>{let entry=fresh.into_iter().next()?;let r=if next.unwrap_or(false){q.play_next(entry)}else{q.enqueue_up_next(entry)};reset=r;r},
 "autoplay"=>{let entry=fresh.into_iter().next()?;q.entries.push(entry);true},
 "confirm"=>{q.expect_playback(1);q.confirm_playback(1);true},
 "shuffle"=>{q.toggle_shuffle_with_history(true);true},
 "remove"=>q.remove_many(&offsets.unwrap_or_default()).is_some(),
 "move"=>{
 let len=q.entries.len();let mut offsets=offsets.unwrap_or_default();offsets.retain(|i|*i<len);offsets.sort_unstable();offsets.dedup();
 let set:HashSet<_>=offsets.iter().copied().collect();let dest=destination.unwrap_or(0).min(len);
 let tokens:Vec<_>=q.entries.iter().map(|e|e.track.id.clone()).collect();
 let mut order:Vec<_>=tokens.iter().enumerate().filter(|(i,_)|!set.contains(i)).map(|(_,s)|s.clone()).collect();
 let moving=offsets.iter().map(|i|tokens[*i].clone()).collect::<Vec<_>>();let at=dest.saturating_sub(offsets.iter().filter(|i|**i<dest).count()).min(order.len());
 order.splice(at..at,moving);for(i,token)in order.iter().enumerate(){let Some(from)=q.entries.iter().position(|e|&e.track.id==token)else{return None};if from!=i{q.move_track(from,if from<i{i+1}else{i});}}true
 },_=>return None,
 };
 state.entries=q.entries.iter().map(|e|{let mut m=data.remove(&e.track.id)?;m.queued=e.queued;Some(m)}).collect::<Option<Vec<_>>>()?;
 state.index=q.index;state.unshuffled=q.mobile_order();state.played=q.mobile_played().into_iter().collect();
 if reset{state.position=0.0}
 Some(Response{state,changed})
}
#[unsafe(no_mangle)]
pub extern "C" fn aeri_core_abi_version()->u32{11}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn aeri_queue_apply(input:*const c_char)->*mut c_char{
 if input.is_null(){return std::ptr::null_mut()}
 std::panic::catch_unwind(||{
  let bytes=unsafe{CStr::from_ptr(input)}.to_bytes();
  let req:Request=serde_json::from_slice(bytes).ok()?;
  let result=apply(req)?;
  CString::new(serde_json::to_vec(&result).ok()?).ok().map(CString::into_raw)
 }).ok().flatten().unwrap_or(std::ptr::null_mut())
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn aeri_string_free(ptr:*mut c_char){if !ptr.is_null(){drop(unsafe{CString::from_raw(ptr)})}}
fn seconds(v:f64)->Duration{Duration::from_secs_f64(if v.is_finite(){v.clamp(0.0,1e9)}else{0.0})}
#[unsafe(no_mangle)]
pub extern "C" fn aeri_clock_position(sample:f64,length:f64,age:f64,rate:f64,playing:bool)->f64{
 let now=Instant::now();let at=now.checked_sub(seconds(age.min(0.25))).unwrap_or(now);
 clock::Elsewhere{playing,pos:seconds(sample),at,length:seconds(length),speed:if rate.is_finite(){rate.clamp(0.0,8.0)as f32}else{0.0},volume:1.0}.position(now).as_secs_f64()
}
#[unsafe(no_mangle)]
pub extern "C" fn aeri_seek_position(sample:f64,length:f64)->f64{
 if !length.is_finite()||length<=0.0{0.0}else{aeri_clock_position(sample,length,0.0,0.0,false)}
}
#[cfg(test)]mod bridge_tests{use super::*;#[test]fn actual_clock_clamps_and_advances(){assert_eq!(aeri_seek_position(9.,5.),5.);assert_eq!(aeri_seek_position(f64::NAN,5.),0.);assert!((aeri_clock_position(2.,8.,0.2,1.,true)-2.2).abs()<0.001);assert_eq!(aeri_clock_position(2.,8.,0.2,1.,false),2.);}}

mod link_pair;mod link_client;
