impl Queue {
 pub(crate) fn mobile_restore(entries:Vec<Entry>,index:Option<usize>,unshuffled:Option<Vec<String>>,played:HashSet<String>,repeat:Repeat)->Self {
  let mut q=Self::new(repeat);q.entries=entries;q.index=index.filter(|&i| i<q.entries.len());q.unshuffled=unshuffled;q.played=played;q
 }
 pub(crate) fn mobile_order(&self)->Option<Vec<String>>{self.unshuffled.clone()}
 pub(crate) fn mobile_played(&self)->HashSet<String>{self.played.clone()}
}
