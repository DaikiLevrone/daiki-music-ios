import SwiftUI
import AVKit
import MediaPlayer
import UIKit
import UniformTypeIdentifiers
import CoreImage

private let accent = Color(red:0.96,green:0.25,blue:0.42)
struct Artwork: View {
    let track:MediaTrack
    let side:CGFloat
    var height:CGFloat?=nil
    var rounded=true
    @EnvironmentObject var library:MusicLibrary
    @State private var image:UIImage?
    private static let cache=NSCache<NSURL,UIImage>()
    var body:some View{
        ZStack{
            RoundedRectangle(cornerRadius:rounded ? 9:0).fill(Color.secondary.opacity(0.13))
            if let image{Image(uiImage:image).resizable().scaledToFill()}
            else {
                #if DEBUG && targetEnvironment(simulator)
                if track.id.hasPrefix("preview-") {
                    let palette:[Color]=[.pink,.indigo,.teal,.orange,.purple,.blue]
                    let c=palette[(Int(track.id.split(separator:"-").last ?? "0") ?? 0)%palette.count]
                    ZStack { LinearGradient(colors:[c,.black],startPoint:.topLeading,endPoint:.bottomTrailing); Circle().stroke(.white.opacity(0.45),lineWidth:side*0.045).padding(side*0.18); Image(systemName:"waveform").font(.system(size:side*0.26,weight:.light)).foregroundStyle(.white) }
                } else {Image(systemName:"music.note").font(.system(size:side*0.32,weight:.semibold)).foregroundStyle(.secondary)}
                #else
                Image(systemName:"music.note").font(.system(size:side*0.32,weight:.semibold)).foregroundStyle(.secondary)
                #endif
            }
        }.frame(width:side,height:height ?? side).clipped().clipShape(RoundedRectangle(cornerRadius:rounded ? 9:0))
        .task(id:track.id){
            image=nil;if let item=library.resolvedTrack(track),let local=library.deviceArtwork(item,side:side*2){image=local;return};guard let url=library.imageURL(track)else{return}
            if let hit=Self.cache.object(forKey:url as NSURL){image=hit;return}
            let data:Data?=url.isFileURL ? (try? Data(contentsOf:url)) : (url.scheme=="https" ? (try? await URLSession.shared.data(from:url).0) : nil)
            if !Task.isCancelled,let data,let decoded=UIImage(data:data){Self.cache.setObject(decoded,forKey:url as NSURL);image=decoded}
        }
    }
}
struct SystemVolume:UIViewRepresentable {
    func makeUIView(context:Context)->MPVolumeView { let v=MPVolumeView();v.showsRouteButton=false;return v }
    func updateUIView(_ uiView:MPVolumeView,context:Context){}
}
struct AirPlayButton:UIViewRepresentable{
    func makeUIView(context:Context)->AVRoutePickerView {let view=AVRoutePickerView();view.tintColor = .white;view.activeTintColor = .systemPink;view.prioritizesVideoDevices=false;return view}
    func updateUIView(_ uiView:AVRoutePickerView,context:Context){}
}
struct TrackRow:View{
    let track:MediaTrack
    var context:[MediaTrack]?=nil
    var onPlay:()->Void={}
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    var body:some View{
        Button {
            player.play(track,in:context)
            if library.resolvedTrack(track) != nil { onPlay() }
        } label:{
            HStack(spacing:12){
                Artwork(track:track,side:54)
                VStack(alignment:.leading,spacing:3){
                    Text(track.title).font(.body.weight(.medium)).lineLimit(1).foregroundStyle(player.current?.id==track.id ? accent : .primary)
                    Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if library.resolvedTrack(track) == nil {Image(systemName:"music.note").font(.subheadline).foregroundStyle(.tertiary)}
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        .contextMenu{
            Button(library.favorites.contains(track.id) ? "Quitar favorito":"Favorito",systemImage:"star"){library.toggleFavorite(track)}
            if library.resolvedTrack(track) != nil{
                Button("Reproducir siguiente",systemImage:"text.insert"){player.enqueue(track,next:true)}
                Button("Añadir a la cola",systemImage:"text.append"){player.enqueue(track)}
            }
            if library.resolvedTrack(track) == nil {Button("Vincular fuente de audio",systemImage:"link.badge.plus"){player.linkSource(track,in:context)}}
        }
    }
}
struct Rail:View{
    let title:String
    let tracks:[MediaTrack]
    var side:CGFloat=156
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var library:MusicLibrary
    var body:some View{
        if !tracks.isEmpty{
            VStack(alignment:.leading,spacing:12){
                Text(title).font(.title3.bold()).padding(.horizontal,20)
                ScrollView(.horizontal){
                    LazyHStack(alignment:.top,spacing:12){
                        ForEach(tracks){track in
                            Button{
                                player.play(track,in:tracks)
                            }label:{
                                VStack(alignment:.leading,spacing:6){
                                    Artwork(track:track,side:side)
                                    Text(track.title).font(.subheadline.weight(.medium)).lineLimit(2).foregroundStyle(.primary)
                                    Text(track.artist).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                                }.frame(width:side,alignment:.leading)
                            }.buttonStyle(.plain).contextMenu{
                                Button("Favorito",systemImage:"star"){library.toggleFavorite(track)}
                                if library.resolvedTrack(track) != nil{Button("Reproducir siguiente",systemImage:"text.insert"){player.enqueue(track,next:true)}}
                            }
                        }
                    }.padding(.horizontal,20)
                }.scrollIndicators(.hidden)
            }.padding(.vertical,8)
        }
    }
}
struct HeroReferenceRail:View{
    let title:String
    let tracks:[MediaTrack]
    let width:CGFloat
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var library:MusicLibrary
    var body:some View{
        if !tracks.isEmpty{
            VStack(alignment:.leading,spacing:11){
                Text(title).font(.title3.bold()).padding(.horizontal,20)
                ScrollView(.horizontal){
                    LazyHStack(spacing:12){
                        ForEach(tracks){track in
                            Button{
                                player.play(track,in:tracks)
                            }label:{
                                ZStack(alignment:.bottomLeading){
                                    Artwork(track:track,side:width,height:width*0.72)
                                    LinearGradient(colors:[.clear,.black.opacity(0.86)],startPoint:.center,endPoint:.bottom)
                                    VStack(alignment:.leading,spacing:5){
                                        Text(track.title).font(.headline.weight(.semibold)).lineLimit(2)
                                        Text(track.artist).font(.subheadline).lineLimit(2).foregroundStyle(.white.opacity(0.78))
                                    }.padding(14).foregroundStyle(.white)
                                }.frame(width:width,height:width*0.72).clipShape(RoundedRectangle(cornerRadius:13))
                            }.buttonStyle(.plain).contextMenu{
                                Button("Favorito",systemImage:"star"){library.toggleFavorite(track)}
                                if library.resolvedTrack(track) != nil{Button("Reproducir siguiente",systemImage:"text.insert"){player.enqueue(track,next:true)}}
                            }
                        }
                    }.padding(.horizontal,20)
                }.scrollIndicators(.hidden)
            }.padding(.vertical,6)
        }
    }
}
struct ReferenceSongShelf:View{
    let shelf:OriginalShelf
    let width:CGFloat
    var body:some View{
        if !shelf.tracks.isEmpty{
            VStack(alignment:.leading,spacing:8){
                Text(shelf.title).font(.title3.bold()).padding(.horizontal,20)
                ScrollView(.horizontal){
                    LazyHStack(alignment:.top,spacing:16){
                        ForEach(Array(stride(from:0,to:shelf.tracks.count,by:max(1,shelf.rowCount))),id:\.self){start in
                            VStack(alignment:.leading,spacing:8){
                                ForEach(Array(shelf.tracks[start..<min(start+shelf.rowCount,shelf.tracks.count)])){t in
                                    TrackRow(track:t,context:shelf.tracks)
                                    Divider().padding(.leading,66)
                                }
                            }.frame(width:width)
                        }
                    }.padding(.horizontal,20)
                }.scrollIndicators(.hidden)
            }.padding(.vertical,7)
        }
    }
}
struct ReferenceStationGrid:View{
    let shelf:OriginalShelf
    @EnvironmentObject var player:MusicPlayer
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Text(shelf.title).font(.title3.bold()).padding(.horizontal,20)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:12){
                ForEach(Array(shelf.tracks.prefix(6))){t in
                    Button{player.play(t,in:shelf.tracks)}label:{
                        VStack(spacing:5){Artwork(track:t,side:96);Text(t.title).font(.caption.weight(.medium)).lineLimit(2).foregroundStyle(.primary)}
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,20)
        }.padding(.vertical,6)
    }
}
struct ReferenceFeedShelf:View{
    let shelf:OriginalShelf
    let width:CGFloat
    var hero=false
    var stations=false
    var body:some View{
        if stations && !shelf.songGrid{ReferenceStationGrid(shelf:shelf)}
        else if hero{HeroReferenceRail(title:shelf.title,tracks:shelf.tracks,width:min(390,max(220,width*0.82)))}
        else if shelf.songGrid{ReferenceSongShelf(shelf:shelf,width:min(430,max(240,width*0.86)))}
        else{Rail(title:shelf.title,tracks:shelf.tracks,side:min(210,max(130,width*0.405)))}
    }
}
struct HomePage:View{
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var account:GoogleAccount
    @State private var settings=false
    var body:some View{
        NavigationStack{
            GeometryReader{geo in
            ScrollView{
                VStack(alignment:.leading,spacing:23){
                    if library.all.isEmpty{
                        ContentUnavailableView("Tu música, a tu manera",systemImage:"music.note.list",description:Text("Conecta tu cuenta o importa tus archivos de audio.")).padding(.top,45)
                        Button{settings=true}label:{Label("Configurar cuenta",systemImage:"person.crop.circle").font(.headline)}
                            .buttonStyle(.borderedProminent).tint(accent).frame(maxWidth:.infinity)
                    }
                    if library.originalHome.isEmpty {
                        if !library.playlists.isEmpty {
                            Label("Tu biblioteca de Google",systemImage:"music.note.list").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal,20)
                        }
                    } else {
                        ForEach(Array(library.originalHome.enumerated()),id:\.element.id){index,shelf in
                            ReferenceFeedShelf(shelf:shelf,width:geo.size.width,hero:index==0)
                        }
                    }
                    if library.originalHome.isEmpty{
                    Rail(title:"Escuchado recientemente",tracks:library.recentTracks())
                    Rail(title:"Tus favoritos",tracks:library.all.filter{library.favorites.contains($0.id)})
                    ForEach(library.playlists.filter{!$0.tracks.isEmpty}.prefix(12)){list in Rail(title:list.name,tracks:Array(list.tracks.prefix(20)))}
                    Rail(title:"Añadido recientemente",tracks:Array(library.local.prefix(20)))
                    }
                }.padding(.bottom,18)
            }.scrollIndicators(.hidden)
            }.navigationTitle("Inicio").navigationBarTitleDisplayMode(.large)
                .toolbar{ToolbarItem(placement:.topBarTrailing){Button{settings=true}label:{Image(systemName:"person.crop.circle").font(.title3)}}}
                .sheet(isPresented:$settings){AccountPage()}
                .refreshable{await account.restore()}
        }
    }
}
struct FeedPage:View {
    let title:String
    let keywords:[String]
    @EnvironmentObject var library:MusicLibrary
    @State private var settings=false
    var body:some View {
        NavigationStack { GeometryReader{geo in ScrollView {
            let shelves=library.originalHome.filter { shelf in keywords.contains { shelf.title.localizedCaseInsensitiveContains($0) } }
            if shelves.isEmpty { ContentUnavailableView("Sin secciones disponibles",systemImage:"music.note.list",description:Text("Se muestran únicamente las secciones existentes del feed original.")) }
            else { ForEach(Array(shelves.enumerated()),id:\.element.id){idx,shelf in ReferenceFeedShelf(shelf:shelf,width:geo.size.width,hero:title=="Novedades" && idx==0,stations:title=="Radio" && idx==0)} }
        }.scrollIndicators(.hidden)}.navigationTitle(title).navigationBarTitleDisplayMode(.large)
            .toolbar{ToolbarItem(placement:.topBarTrailing){Button{settings=true}label:{Image(systemName:"person.crop.circle").font(.title3)}}}
            .sheet(isPresented:$settings){AccountPage()}
        }
    }
}
struct CollectionReferencePage:View{
    let name:String
    let tracks:[MediaTrack]
    var byline:String=""
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var library:MusicLibrary
    @State private var tint=Color(red:0.22,green:0.20,blue:0.22)
    private var playable:[MediaTrack]{tracks.compactMap{library.resolvedTrack($0)}}
    private func play(shuffle:Bool){
        let ordered=shuffle ? playable.shuffled():playable
        if let first=ordered.first{player.play(first,in:ordered)}
        else if let first=tracks.first{player.play(first,in:tracks)}
    }
    var body:some View{
        GeometryReader{geo in
            ScrollView{
                VStack(alignment:.leading,spacing:18){
                    VStack(spacing:8){
                        if let first=tracks.first{Artwork(track:first,side:min(geo.size.width*0.72,350)).shadow(color:.black.opacity(0.18),radius:12,y:8)}
                        Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                        Text(byline.isEmpty ? (tracks.first?.artist ?? ""):byline).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.76))
                        Text("\(tracks.count) canciones").font(.caption).foregroundStyle(.white.opacity(0.62))
                        HStack(spacing:13){
                            Button{play(shuffle:true)}label:{Image(systemName:"shuffle").font(.headline).frame(width:46,height:46).background(.white.opacity(0.18),in:Circle())}
                            Button{play(shuffle:false)}label:{Label("Reproducir",systemImage:"play.fill").font(.headline).padding(.horizontal,27).frame(height:46).foregroundStyle(.black).background(.white,in:Capsule())}
                            Menu {
                                if let first=tracks.first{Button("Favorito",systemImage:"star"){library.toggleFavorite(first)}}
                                if !playable.isEmpty{Button("Añadir a la cola",systemImage:"text.append"){for t in playable{player.enqueue(t)}}}
                            }label:{Image(systemName:"ellipsis").font(.headline).frame(width:46,height:46).background(.white.opacity(0.18),in:Circle())}
                        }.buttonStyle(.plain).padding(.top,4)
                    }.frame(maxWidth:.infinity).padding(.top,12)
                    VStack(spacing:13){
                        ForEach(Array(tracks.enumerated()),id:\.element.id){i,t in
                            HStack(spacing:11){
                                Text(player.current?.id==t.id ? "♪":"\(i+1)").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.62)).frame(width:22)
                                Button{player.play(t,in:tracks)}label:{
                                    VStack(alignment:.leading,spacing:3){Text(t.title).font(.body.weight(.medium)).lineLimit(1);Text(t.artist).font(.caption).foregroundStyle(.white.opacity(0.68)).lineLimit(1)}.frame(maxWidth:.infinity,alignment:.leading)
                                }.buttonStyle(.plain)
                                Menu{
                                    Button("Favorito",systemImage:"star"){library.toggleFavorite(t)}
                                    if library.resolvedTrack(t) != nil{Button("Reproducir siguiente",systemImage:"text.insert"){player.enqueue(t,next:true)};Button("Añadir a la cola",systemImage:"text.append"){player.enqueue(t)}}
                                    if library.resolvedTrack(t) == nil{Button("Vincular fuente",systemImage:"link.badge.plus"){player.linkSource(t,in:tracks)}}
                                }label:{Image(systemName:"ellipsis").frame(width:32,height:34)}
                            }
                            Divider().overlay(.white.opacity(0.09)).padding(.leading,34)
                        }
                    }.padding(.horizontal,20)
                    if tracks.isEmpty{ContentUnavailableView("Sin canciones",systemImage:"music.note.list")}
                }.padding(.bottom,24).foregroundStyle(.white)
            }.scrollIndicators(.hidden)
            .background(LinearGradient(colors:[tint,tint.opacity(0.72),Color.black.opacity(0.9)],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
        }.navigationTitle(name).navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark,for:.navigationBar)
        .task(id:tracks.first?.id){
            guard let track=tracks.first,let url=library.imageURL(track),
                  let data:Data=url.isFileURL ? (try? Data(contentsOf:url)) : (url.scheme=="https" ? (try? await URLSession.shared.data(from:url).0):nil),
                  let image=UIImage(data:data),let ci=CIImage(image:image),
                  let f=CIFilter(name:"CIAreaAverage",parameters:[kCIInputImageKey:ci,kCIInputExtentKey:CIVector(cgRect:ci.extent)]),let output=f.outputImage else{return}
            var px=[UInt8](repeating:0,count:4);CIContext(options:[.workingColorSpace:NSNull()]).render(output,toBitmap:&px,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),format:.RGBA8,colorSpace:nil)
            tint=Color(red:Double(px[0])/255*0.76,green:Double(px[1])/255*0.76,blue:Double(px[2])/255*0.76)
        }
    }
}
struct ArtistReferencePage:View{
    let name:String
    let tracks:[MediaTrack]
    @EnvironmentObject var player:MusicPlayer
    var body:some View{
        GeometryReader{geo in
            ScrollView{
                VStack(alignment:.leading,spacing:20){
                    ZStack(alignment:.bottom){
                        if let art=tracks.first{
                            Artwork(track:art,side:geo.size.width,height:min(380,geo.size.width*0.84),rounded:false)
                                .mask(LinearGradient(colors:[.black,.black,.clear],startPoint:.top,endPoint:.bottom))
                        }
                        VStack(spacing:12){
                            Text(name).font(.largeTitle.bold()).multilineTextAlignment(.center)
                            Button{
                                if let item=tracks.compactMap({player.library.resolvedTrack($0)}).first{player.play(item,in:tracks)}
                                else if let first=tracks.first{player.play(first,in:tracks)}
                            }label:{
                                Image(systemName:"play.fill").font(.system(size:25,weight:.semibold)).frame(width:60,height:60).foregroundStyle(.black).background(.white,in:Circle())
                            }.buttonStyle(.plain).accessibilityLabel("Reproducir artista")
                        }.foregroundStyle(.white).padding(.bottom,18).padding(.horizontal,18)
                    }.background(Color.black.opacity(0.84))
                    VStack(alignment:.leading,spacing:10){
                        Text("Canciones principales").font(.title2.bold())
                        ForEach(Array(tracks.prefix(12))){t in TrackRow(track:t,context:tracks);Divider()}
                    }.padding(.horizontal,20)
                    let collections=Dictionary(grouping:tracks.filter{!$0.album.isEmpty},by:{$0.album})
                    if !collections.isEmpty{
                        VStack(alignment:.leading,spacing:10){
                            Text("Álbumes").font(.title2.bold()).padding(.horizontal,20)
                            ScrollView(.horizontal){
                                LazyHStack(alignment:.top,spacing:12){
                                    ForEach(collections.keys.sorted(),id:\.self){album in
                                        if let items=collections[album],let first=items.first{
                                            NavigationLink{CollectionReferencePage(name:album,tracks:items,byline:name)}label:{
                                                VStack(alignment:.leading,spacing:6){Artwork(track:first,side:155);Text(album).font(.subheadline.weight(.medium)).lineLimit(1);Text(name).font(.caption).foregroundStyle(.secondary)}.frame(width:155,alignment:.leading)
                                            }.buttonStyle(.plain)
                                        }
                                    }
                                }.padding(.horizontal,20)
                            }.scrollIndicators(.hidden)
                        }
                    }
                }.padding(.bottom,25)
            }.scrollIndicators(.hidden)
        }.navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}
struct GroupedLibraryPage:View {
    let title:String
    let groups:[String:[MediaTrack]]
    var body:some View {
        List(groups.keys.sorted(),id:\.self){key in NavigationLink {
            if title=="Artistas"{ArtistReferencePage(name:key,tracks:groups[key] ?? [])}
            else if title=="Álbumes"{CollectionReferencePage(name:key,tracks:groups[key] ?? [])}
            else{TrackList(name:key,tracks:groups[key] ?? [])}
        } label:{Label(key,systemImage:"music.note.list")} }.listStyle(.plain).navigationTitle(title)
    }
}
struct LibraryPage:View{
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var account:GoogleAccount
    @State private var importer=false
    @State private var settings=false
    @State private var addURL=false
    @State private var urlTitle=""
    @State private var urlArtist=""
    @State private var urlText=""
    @State private var editingSections=false
    @AppStorage("libraryHiddenSections") private var hiddenSections=""
    private var hidden:Set<String>{Set(hiddenSections.split(separator:"|").map(String.init))}
    private func toggleSection(_ key:String){var h=hidden;if h.contains(key){h.remove(key)}else{h.insert(key)};hiddenSections=h.sorted().joined(separator:"|")}
    private func visible(_ key:String)->Bool{!hidden.contains(key)}
    var body:some View{
        NavigationStack{
            List{
                Section{
                    if visible("playlists"){NavigationLink{List(library.playlists){list in NavigationLink{PlaylistPage(id:list.id)}label:{Label(list.name,systemImage:"music.note.list")}}.navigationTitle("Playlists")}label:{Label("Playlists",systemImage:"music.note.list")}}
                    if visible("artists"){NavigationLink{GroupedLibraryPage(title:"Artistas",groups:Dictionary(grouping:library.all,by:{$0.artist}))}label:{Label("Artistas",systemImage:"music.mic")}}
                    if visible("albums"){NavigationLink{GroupedLibraryPage(title:"Álbumes",groups:Dictionary(grouping:library.all.filter{!$0.album.isEmpty},by:{$0.album}))}label:{Label("Álbumes",systemImage:"square.stack")}}
                    if visible("downloads"){NavigationLink{TrackList(name:"Descargas",tracks:library.local.filter{$0.source == .file})}label:{Label("Descargas",systemImage:"arrow.down.circle")}}
                    if visible("favorites"){NavigationLink{TrackList(name:"Favoritos",tracks:library.all.filter{library.favorites.contains($0.id)})}label:{Label("Favoritos",systemImage:"star")}}
                    if visible("songs"){NavigationLink{TrackList(name:"Canciones",tracks:library.all)}label:{Label("Canciones",systemImage:"music.note")}}
                    if visible("history"){NavigationLink{TrackList(name:"Historial",tracks:library.recentTracks())}label:{Label("Historial",systemImage:"clock")}}
                }
                let recent=library.recentTracks()
                if !recent.isEmpty{
                    Section{
                        Text("Recientes").font(.title2.bold()).listRowSeparator(.hidden)
                        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading,spacing:14){
                            ForEach(Array(recent.prefix(20))){t in
                                NavigationLink{
                                    if t.album.isEmpty{TrackList(name:t.title,tracks:[t])}
                                    else{CollectionReferencePage(name:t.album,tracks:library.all.filter{$0.album==t.album},byline:t.artist)}
                                }label:{
                                    VStack(alignment:.leading,spacing:5){Artwork(track:t,side:145);Text(t.album.isEmpty ? t.title:t.album).font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(.primary);Text(t.artist).font(.caption).lineLimit(1).foregroundStyle(.secondary)}
                                }.buttonStyle(.plain)
                            }
                        }.listRowSeparator(.hidden)
                    }
                }
                if !library.appleLibraryTracks.isEmpty {
                    Section("Apple Music · descargadas"){
                        ForEach(library.appleLibraryTracks){t in TrackRow(track:t,context:library.appleLibraryTracks)}
                    }
                }
                Section("Archivos de audio"){
                    ForEach(library.localAudio){t in TrackRow(track:t,context:library.localAudio)}
                    Button("Importar archivos o carpeta",systemImage:"plus"){importer=true}
                    Button("Conectar biblioteca del iPhone",systemImage:"music.note.house"){Task{await library.connectDeviceLibrary()}}
                    Button("Añadir URL de audio autorizada",systemImage:"link"){addURL=true}
                }
            }.listStyle(.plain).navigationTitle("Biblioteca").navigationBarTitleDisplayMode(.large)
                .toolbar{
                    ToolbarItemGroup(placement:.topBarTrailing){
                        Menu {
                            Button("Importar audio",systemImage:"plus"){importer=true}
                            Button("Añadir URL autorizada",systemImage:"link"){addURL=true}
                        }label:{Image(systemName:"music.note.list").font(.body)}
                        Menu {
                            Button("Editar secciones",systemImage:"line.3.horizontal.decrease"){editingSections=true}
                        }label:{Image(systemName:"ellipsis").font(.body)}
                        Button{settings=true}label:{Image(systemName:"person.crop.circle").font(.title3)}
                    }
                }
                .sheet(isPresented:$settings){AccountPage()}
                .sheet(isPresented:$editingSections){NavigationStack{List{
                    ForEach([("playlists","Playlists"),("artists","Artistas"),("albums","Álbumes"),("songs","Canciones"),("downloads","Descargas"),("favorites","Favoritos"),("history","Historial")],id:\.0){item in
                        Button{toggleSection(item.0)}label:{HStack{Image(systemName:visible(item.0) ? "checkmark.circle.fill":"circle").foregroundStyle(visible(item.0) ? accent:.secondary);Text(item.1).foregroundStyle(.primary);Spacer()}}
                    }
                }.listStyle(.plain).navigationTitle("Editar secciones").toolbar{ToolbarItem(placement:.confirmationAction){Button("Listo"){editingSections=false}}}}}
                .sheet(isPresented:$addURL){NavigationStack{Form{
                    TextField("Título",text:$urlTitle);TextField("Artista",text:$urlArtist)
                    TextField("URL HTTPS",text:$urlText).keyboardType(.URL).autocapitalization(.none).autocorrectionDisabled()
                    Text("Añade únicamente archivos o streams que estés autorizado a reproducir.").font(.footnote)
                    Button("Guardar"){if let url=URL(string:urlText){library.addAuthorizedURL(title:urlTitle,artist:urlArtist,url:url);addURL=false;urlTitle="";urlArtist="";urlText=""}}
                    .disabled(urlTitle.isEmpty || !urlText.hasPrefix("https://"))
                }.navigationTitle("Fuente de audio").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancelar"){addURL=false}}}}}
                .fileImporter(isPresented:$importer,allowedContentTypes:[.audio,.folder],allowsMultipleSelection:true){result in
                    switch result {case .success(let urls):Task{await library.importAuthorizedSelection(urls)}
                    case .failure(let error):library.error=error.localizedDescription}
                }
        }
    }
}
struct TrackList:View{let name:String;let tracks:[MediaTrack];var body:some View{List(tracks){t in TrackRow(track:t,context:tracks)}.navigationTitle(name)}}
struct PlaylistPage:View{
    let id:String
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var account:GoogleAccount
    var body:some View{
        let list=library.playlists.first{$0.id==id}
        CollectionReferencePage(name:list?.name ?? "Playlist",tracks:list?.tracks ?? [])
            .task(id:id){await account.loadPlaylist(id)}
    }
}
struct SearchPage:View{
    @EnvironmentObject var library:MusicLibrary
    @State private var q=""
    @State private var scope=0
    @AppStorage("recentSearches") private var recent=""
    @State private var settings=false
    let categories:[(String,Color)]=[("Éxitos",.yellow),("Pop",.pink),("Alternativa",.green),("Hip-hop",.blue),("Country",.orange),("Dance",.teal),("Rock",.red),("Latina",.pink),("R&B",.purple),("Electrónica",.indigo),("Clásica",.brown),("Relajación",.green)]
    var body:some View{
        NavigationStack{
            ScrollView{
                VStack(alignment:.leading,spacing:15){
                    if q.isEmpty{
                        if !recent.isEmpty{
                            HStack{Text("Búsquedas recientes").font(.title3.bold());Spacer();Button("Borrar"){recent=""}.font(.subheadline)}
                            ForEach(recent.split(separator:"|").prefix(7).map(String.init),id:\.self){term in
                                HStack(spacing:12){
                                    Button{q=term}label:{Label(term,systemImage:"clock").foregroundStyle(.primary).frame(maxWidth:.infinity,alignment:.leading)}
                                    Button{recent=recent.split(separator:"|").map(String.init).filter{$0 != term}.joined(separator:"|")}label:{Image(systemName:"xmark").font(.caption).foregroundStyle(.secondary)}
                                }.buttonStyle(.plain).padding(.vertical,6)
                                Divider()
                            }
                        }
                        Text("Explorar categorías").font(.title2.bold())
                        LazyVGrid(columns:[GridItem(.flexible(),spacing:12),GridItem(.flexible(),spacing:12)],spacing:12){
                            ForEach(categories,id:\.0){item in Button{q=item.0}label:{ZStack(alignment:.bottomLeading){
                                RoundedRectangle(cornerRadius:13).fill(item.1.gradient)
                                if let art=library.search(item.0).first{
                                    Artwork(track:art,side:110,height:110,rounded:false).opacity(0.40).blendMode(.multiply).frame(maxWidth:.infinity,alignment:.trailing)
                                }else{
                                    Image(systemName:"music.note").font(.system(size:50,weight:.bold)).foregroundStyle(.white.opacity(0.19)).rotationEffect(.degrees(-15)).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing).padding(10)
                                }
                                Text(item.0).font(.headline.bold()).foregroundStyle(.white).padding(13)
                            }.frame(height:96).clipShape(RoundedRectangle(cornerRadius:13))}.buttonStyle(.plain)}
                        }
                    }else{
                        Picker("Buscar en",selection:$scope){Text("Catálogo").tag(0);Text("Biblioteca").tag(1)}.pickerStyle(.segmented)
                        let found=library.search(q).filter{scope==0 || library.resolvedTrack($0) != nil}
                        if found.isEmpty{ContentUnavailableView.search(text:q)}
                        else{
                            Text("Resultados principales").font(.title2.bold())
                            if let artist=found.first?.artist,!artist.isEmpty,artist.localizedCaseInsensitiveContains(q){
                                let artistTracks=library.catalog.filter{$0.artist==artist}
                                NavigationLink{ArtistReferencePage(name:artist,tracks:artistTracks.isEmpty ? found:artistTracks)}label:{
                                    HStack(spacing:12){Artwork(track:found[0],side:58).clipShape(Circle());VStack(alignment:.leading){Text(artist).font(.headline);Text("Artista").font(.subheadline).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").foregroundStyle(.secondary)}
                                }.buttonStyle(.plain)
                            }
                            ForEach(Array(found.prefix(5))){t in TrackRow(track:t,context:found);Divider()}
                            if found.count>5{Text("Canciones").font(.title2.bold());ForEach(Array(found.dropFirst(5))){t in TrackRow(track:t,context:found);Divider()}}
                        }
                    }
                }.padding(20)
            }.navigationTitle("Buscar").navigationBarTitleDisplayMode(.large)
            .searchable(text:$q,placement:.navigationBarDrawer(displayMode:.always),prompt:"Artistas, canciones, letras y más")
            .toolbar{ToolbarItem(placement:.topBarTrailing){Button{settings=true}label:{Image(systemName:"person.crop.circle").font(.title3)}}}
            .sheet(isPresented:$settings){AccountPage()}
            .onSubmit(of:.search){let term=q.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:"|",with:"");if !term.isEmpty{recent=([term]+recent.split(separator:"|").map(String.init).filter{$0 != term}).prefix(8).joined(separator:"|")}}
        }
    }
}
struct AccountPage:View{
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var account:GoogleAccount
    @Environment(\.dismiss) var dismiss
    @State private var importFeed=false
    var body:some View{NavigationStack{
        Form{
            Section("Cuenta"){
                if account.connected {Text(library.accountName.isEmpty ? "Cuenta conectada":library.accountName);Button("Actualizar biblioteca"){Task{await account.restore()}};Button("Cerrar sesión",role:.destructive){account.logout()}}
                else{Button("Iniciar sesión con Google"){account.signIn()}}
                if account.loading{ProgressView("Sincronizando…")}
                if let err=account.error{Text(err).font(.footnote).foregroundStyle(.secondary)}
            }
            Section("Feed original Aeri"){
                Button("Seleccionar home.json autorizado",systemImage:"folder"){importFeed=true}
                Text("Lee las secciones originales en su orden. No solicita contraseñas ni cookies. La API oficial de Google no expone el FYP de YouTube Music.").font(.footnote)
            }
            Section("Apple Music · biblioteca descargada"){
                Button("Conectar biblioteca oficial",systemImage:"music.note.house"){Task{await library.connectAppleLibrary()}}
                .disabled(library.appleLibraryConnecting)
                if library.appleLibraryConnecting{ProgressView("Conectando...")}
                Text(library.appleLibraryStatus).font(.footnote)
                Text("Usa únicamente tus canciones descargadas mediante el reproductor oficial con tu autorización. No busca en el catálogo ni extrae archivos de audio.").font(.footnote)
                if library.appleLibraryConnected{Button("Desconectar",role:.destructive){player.disconnectAppleLibrary()}}
            }
            Section("Audio del dispositivo"){
                Button("Conectar biblioteca de música del iPhone",systemImage:"music.note.house"){Task{await library.connectDeviceLibrary()}}
                Text(library.deviceAudioStatus).font(.footnote)
                Text("Las canciones de tu catálogo se enlazan automáticamente cuando existe audio autorizado en tu biblioteca local. No se vuelve a pedir un archivo para cada canción.").font(.footnote)
            }
        }.fileImporter(isPresented:$importFeed,allowedContentTypes:[.json]){result in if case .success(let url)=result{library.importOriginalHome(url)}}.navigationTitle("Cuenta").toolbar{ToolbarItem(placement:.confirmationAction){Button("Listo"){dismiss()}}}
    }}
}
struct MiniPlayer:View{
    @EnvironmentObject var player:MusicPlayer
    let open:()->Void
    var compact=false
    var body:some View{
        if let track=player.current{
            HStack(spacing:10){
                Button(action:open){HStack(spacing:9){Artwork(track:track,side:42);VStack(alignment:.leading,spacing:2){Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1);if !compact{Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)}};Spacer(minLength:0)}}.buttonStyle(.plain)
                .simultaneousGesture(DragGesture(minimumDistance:28).onEnded{v in
                    if abs(v.translation.width)>max(35,abs(v.translation.height)*1.5){if v.translation.width<0{player.next()}else{player.rewindOrPrevious()}}
                })
                Button{player.toggle()}label:{Image(systemName:player.playing ? "pause.fill":"play.fill").font(.title3.weight(.semibold)).frame(width:32,height:36)}.buttonStyle(.plain).accessibilityLabel(player.playing ? "Pausa":"Reproducir")
                if !compact{Button{player.next()}label:{Image(systemName:"forward.fill").font(.title3.weight(.semibold)).frame(width:34,height:36)}.buttonStyle(.plain).accessibilityLabel("Siguiente")}
            }.padding(.horizontal,12).padding(.vertical,3).foregroundStyle(.primary)
        }
    }
}
@available(iOS 26.0,*)struct NativeAccessory:View{
    @Environment(\.tabViewBottomAccessoryPlacement) var placement
    let open:()->Void
    var body:some View{MiniPlayer(open:open,compact:placement == .inline)}
}
struct SourceLinkPage:View {
    let track:MediaTrack
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @Environment(\.dismiss) var dismiss
    @State private var pickFile=false
    @State private var address=""
    @State private var working=false
    @State private var message:String?
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    HStack(spacing:16){
                        Artwork(track:track,side:94)
                        VStack(alignment:.leading,spacing:5){Text(track.title).font(.title2.bold());Text(track.artist).foregroundStyle(.secondary)}
                        Spacer(minLength:0)
                    }
                    Text("Fuente de audio").font(.title3.bold())
                    Text("Esta canción está en tu catálogo, pero Google no proporciona un archivo de audio. Vincula un archivo o enlace que tengas autorización para reproducir; Daiki Music lo reproducirá aquí.").font(.subheadline).foregroundStyle(.secondary)
                    Button{pickFile=true}label:{Label("Vincular archivo de audio",systemImage:"folder").frame(maxWidth:.infinity)}
                        .buttonStyle(.borderedProminent).tint(accent).disabled(working)
                    VStack(alignment:.leading,spacing:10){
                        Text("Enlace directo autorizado").font(.headline)
                        TextField("https://",text:$address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder)
                        Button{
                            guard let url=URL(string:address.trimmingCharacters(in:.whitespacesAndNewlines)),let linked=library.attachAuthorizedURL(url,to:track) else {message=library.error ?? "Enlace inválido";library.error=nil;return}
                            player.completeSource(linked);dismiss()
                        }label:{Label("Vincular y reproducir",systemImage:"play.fill").frame(maxWidth:.infinity)}
                            .buttonStyle(.bordered).disabled(address.isEmpty || working)
                    }
                    if working{ProgressView("Preparando audio")}
                    if let message{Text(message).font(.footnote).foregroundStyle(.red)}
                }.padding(24)
            }.navigationTitle("Reproducir en Daiki Music").navigationBarTitleDisplayMode(.inline)
                .toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancelar"){player.cancelSource();dismiss()}}}
                .fileImporter(isPresented:$pickFile,allowedContentTypes:[.audio]){result in
                    switch result{
                    case .success(let url):
                        working=true
                        Task{
                            let linked=await library.attachAudio(url,to:track)
                            working=false
                            if let linked{player.completeSource(linked);dismiss()}else{message=library.error;library.error=nil}
                        }
                    case .failure(let err):message=err.localizedDescription
                    }
                }
        }
    }
}
struct RootView:View{
    enum Page:Hashable{case home,new,radio,library,search}
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @EnvironmentObject var account:GoogleAccount
    @State private var selection=Page.home
    @State private var nowPlaying=false
    @State private var previewAccount=false
    @State private var previewDetail=false
    @State private var previewDetailKind=""
    var body:some View{
        Group{
            if #available(iOS 26.0,*){modern}
            else{legacy}
        }.tint(accent).sheet(isPresented:$nowPlaying){NowPlayingPage().presentationDetents([.large]).presentationDragIndicator(.visible)}
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if let route=ProcessInfo.processInfo.environment["DAIKI_PREVIEW"] {
                try? await Task.sleep(for:.seconds(1.5))
                switch route {case "new":selection = .new;case "radio":selection = .radio;case "library":selection = .library;case "search":selection = .search;case "player","lyrics","queue":nowPlaying=true;case "account":previewAccount=true;case "source":player.linkSource(MediaTrack(id:"preview-source",title:"Example track",artist:"Example artist",source:.youtubeMetadata));case "artist","album":previewDetailKind=route;previewDetail=true;default:break}
                return
            }
            #endif
            await account.restore()
            await library.restoreAppleLibrary()
        }
        .sheet(item:$player.requestedSource,onDismiss:{player.cancelSource()}){track in SourceLinkPage(track:track).presentationDetents([.large]).presentationDragIndicator(.visible)}
        .sheet(isPresented:$previewAccount){AccountPage()}
        .sheet(isPresented:$previewDetail){
            NavigationStack{
                if previewDetailKind=="artist"{ArtistReferencePage(name:"Artista de prueba",tracks:library.local)}
                else{CollectionReferencePage(name:"Álbum de prueba",tracks:library.local,byline:"Metadatos de prueba")}
            }
        }
        .overlay(alignment:.top){
            if let notice=player.notice {
                Text(notice).font(.footnote.weight(.medium)).multilineTextAlignment(.center)
                    .padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                    .padding(.horizontal,20).padding(.top,8).allowsHitTesting(false)
                    .accessibilityLabel(notice)
            }
        }
        .alert("Daiki Music",isPresented:Binding(get:{player.error != nil || library.error != nil},set:{if !$0{player.error=nil;library.error=nil}})){Button("Aceptar"){player.error=nil;library.error=nil}}message:{Text(player.error ?? library.error ?? "")}
    }
    @available(iOS 26.0,*)private var modern:some View{
        TabView(selection:$selection){
            Tab("Inicio",systemImage:"house",value:Page.home){HomePage()}
            Tab("Novedades",systemImage:"square.grid.2x2",value:Page.new){FeedPage(title:"Novedades",keywords:["novedad","new","release","lanzamiento"])}
            Tab("Radio",systemImage:"dot.radiowaves.left.and.right",value:Page.radio){FeedPage(title:"Radio",keywords:["radio","station","emisora"])}
            Tab("Biblioteca",systemImage:"music.note.list",value:Page.library){LibraryPage()}
            Tab(value:Page.search,role:.search){SearchPage()}
        }.tabBarMinimizeBehavior(.onScrollDown)
            .tabViewBottomAccessory{if player.current != nil{NativeAccessory(open:{nowPlaying=true})}}
    }
    private var legacy:some View{
        TabView(selection:$selection){
            HomePage().tabItem{Label("Inicio",systemImage:"house")}.tag(Page.home)
            FeedPage(title:"Novedades",keywords:["novedad","new","release","lanzamiento"]).tabItem{Label("Novedades",systemImage:"square.grid.2x2")}.tag(Page.new)
            FeedPage(title:"Radio",keywords:["radio","station","emisora"]).tabItem{Label("Radio",systemImage:"radio")}.tag(Page.radio)
            LibraryPage().tabItem{Label("Biblioteca",systemImage:"music.note.house")}.tag(Page.library)
            SearchPage().tabItem{Label("Buscar",systemImage:"magnifyingglass")}.tag(Page.search)
        }.safeAreaInset(edge:.bottom,spacing:0){if player.current != nil{MiniPlayer(open:{nowPlaying=true}).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:18)).padding(.horizontal,10)}}
    }
}
struct NowPlayingPage:View{
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @Environment(\.dismiss) var dismiss
    @AppStorage("playerPresentationMode") private var mode=0
    @Namespace private var albumMotion
    @State private var value=0.0
    @State private var dragging=false
    @State private var importLyrics=false
    @State private var bg=Color(red:0.18,green:0.10,blue:0.16)
    @AppStorage("playerFullBleedArtwork") private var fullBleed=false
    var body:some View {
        GeometryReader{geo in
            ZStack{
                TimelineView(.animation(minimumInterval:1/60)){ctx in
                    let t=ctx.date.timeIntervalSinceReferenceDate
                    LinearGradient(colors:[bg.opacity(0.94),bg.opacity(0.50),Color.black.opacity(0.88)],startPoint:UnitPoint(x:0.45+0.35*sin(t*0.2),y:0),endPoint:.bottomTrailing)
                }.ignoresSafeArea()
                if let track=player.current{
                    if mode==0 && fullBleed{
                        Artwork(track:track,side:geo.size.width,height:geo.size.height*0.62,rounded:false)
                            .mask(LinearGradient(stops:[.init(color:.black,location:0),.init(color:.black,location:0.62),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                            .frame(maxHeight:.infinity,alignment:.top).ignoresSafeArea(edges:.top)
                            .allowsHitTesting(false)
                    }
                    VStack(spacing: min(19,max(10,geo.size.height*0.024))){
                        HStack{Button{dismiss()}label:{Image(systemName:"chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.58))};Spacer()}.padding(.top,6)
                        if mode==0{
                            if fullBleed{Spacer(minLength:0).frame(maxHeight:.infinity)}
                            else{Artwork(track:track,side:min(geo.size.width-2*min(48,max(24,geo.size.width*0.075)),geo.size.height*0.47)).matchedGeometryEffect(id:"playing-cover",in:albumMotion).shadow(color:.black.opacity(0.28),radius:13,y:9).frame(maxHeight:.infinity)}
                        }
                        HStack(alignment:.center){
                            if mode != 0{Artwork(track:track,side:52).matchedGeometryEffect(id:"playing-cover",in:albumMotion)}
                            VStack(alignment:.leading){Text(track.title).font(.title3.bold()).lineLimit(1);Text(track.artist).font(.body).foregroundStyle(.white.opacity(0.6)).lineLimit(1)}
                            Spacer()
                            Button{library.toggleFavorite(track)}label:{Image(systemName:library.favorites.contains(track.id) ? "star.fill":"star").font(.title2)}
                            Menu{
                                Button("Favorito",systemImage:"star"){library.toggleFavorite(track)}
                                Button(fullBleed ? "Portada cuadrada":"Portada a pantalla completa",systemImage:"rectangle.expand.vertical"){fullBleed.toggle()}
                                Button("Importar letras LRC",systemImage:"text.badge.plus"){importLyrics=true}
                            }label:{Image(systemName:"ellipsis").font(.title2.weight(.semibold)).frame(width:37,height:40)}
                        }
                        if mode==1{LyricsView(track:track)}
                        else if mode==2{queuePanel}
                        VStack(spacing:4){
                            GeometryReader{g in
                                let fraction=min(1,max(0,value/max(player.duration,1)))
                                ZStack(alignment:.leading){
                                    Capsule().fill(.white.opacity(0.27)).frame(height:dragging ? 9:5)
                                    Capsule().fill(.white.opacity(0.90)).frame(width:g.size.width*fraction,height:dragging ? 9:5)
                                }.frame(maxHeight:.infinity).contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance:0).onChanged{v in
                                    if !dragging{dragging=true;player.beginScrub()}
                                    value=Double(min(1,max(0,v.location.x/max(g.size.width,1))))*max(player.duration,1)
                                    player.scrubPreview(value)
                                }.onEnded{_ in dragging=false;player.seek(value)})
                            }.frame(height:22)
                            .accessibilityLabel("Posición de reproducción")
                            .accessibilityValue(format(value))
                            .accessibilityAdjustableAction{direction in
                                if direction == .increment{value=min(player.duration,value+10)}
                                else if direction == .decrement{value=max(0,value-10)}
                                player.seek(value)
                            }
                            HStack{Text(format(value));Spacer();Text("-"+format(max(0,player.duration-value)))}.font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.65))
                        }.onChange(of:player.elapsed){_,new in if !dragging{value=new}}.onAppear{value=player.elapsed}
                        HStack(spacing:edgeSpacing(geo.size.width)){
                            Button{player.rewindOrPrevious()}label:{Image(systemName:"backward.fill").font(.system(size:32,weight:.semibold))}
                            Button{player.toggle()}label:{Image(systemName:player.playing ? "pause.fill":"play.fill").font(.system(size:52,weight:.semibold)).frame(width:72)}
                            Button{player.next()}label:{Image(systemName:"forward.fill").font(.system(size:32,weight:.semibold))}
                        }.frame(maxWidth:.infinity)
                        SystemVolume().frame(height:28)
                        HStack{
                            Button{withAnimation(.spring(response:0.36,dampingFraction:0.84)){mode = mode==1 ? 0:1}}label:{Image(systemName:"quote.bubble").font(.title2)}.foregroundStyle(mode==1 ? accent : .white)
                            Spacer();AirPlayButton().frame(width:36,height:36);Spacer()
                            Button{withAnimation(.spring(response:0.36,dampingFraction:0.84)){mode=mode==2 ? 0:2}}label:{Image(systemName:"list.bullet").font(.title2)}.foregroundStyle(mode==2 ? accent:.white)
                        }.padding(.bottom,10)
                    }.padding(.horizontal,min(48,max(24,geo.size.width*0.075))).foregroundStyle(.white)
                    .fileImporter(isPresented:$importLyrics,allowedContentTypes:[UTType(filenameExtension:"lrc") ?? .plainText]){result in if case .success(let url)=result{library.importLyrics(url,for:track)}}
                    .onChange(of:player.currentArtwork){_,image in if let image{bg=averageColor(image)}}
                }
            }.onAppear{
                #if DEBUG && targetEnvironment(simulator)
                if let r=ProcessInfo.processInfo.environment["DAIKI_PREVIEW"] {mode=r=="lyrics" ? 1 : r=="queue" ? 2 : 0}
                #endif
            }
        }
    }
    private func queuePill(_ glyph:String,on:Bool,action:@escaping ()->Void)->some View{
        Button(action:action){Image(systemName:glyph).font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity).frame(height:35).foregroundStyle(on ? .black:.white).background(on ? Color.white.opacity(0.79):Color.white.opacity(0.13),in:Capsule())}.buttonStyle(.plain)
    }
    private func queueRow(_ t:MediaTrack,index:Int,editable:Bool)->some View{
        Button{player.jump(index)}label:{
            HStack(spacing:10){Artwork(track:t,side:43);VStack(alignment:.leading,spacing:2){Text(t.title).lineLimit(1).font(.subheadline.weight(.medium));Text(t.artist).font(.caption).lineLimit(1).foregroundStyle(.white.opacity(0.58))};Spacer()}
            .foregroundStyle(.white)
        }.buttonStyle(.plain).listRowBackground(Color.clear)
        .swipeActions(edge:.trailing){if editable{Button(role:.destructive){player.removeQueue(IndexSet(integer:index))}label:{Image(systemName:"trash")}}}
    }
    private var queuePanel:some View{
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:8){
                queuePill("shuffle",on:player.shuffle){player.toggleShuffle()}
                queuePill(player.repeatMode==1 ? "repeat.1":"repeat",on:player.repeatMode != 0){player.repeatMode=(player.repeatMode+1)%3}
                queuePill("infinity",on:player.autoplay){player.autoplay.toggle()}
            }
            let upcomingStart=min(player.queue.count,player.index+1)
            let past=Array(player.queue.prefix(min(player.index,player.queue.count)).enumerated())
            let upcoming=Array(player.queue.enumerated().dropFirst(upcomingStart))
            List{
                if !past.isEmpty{
                    Section{ForEach(past,id:\.offset){i,t in queueRow(t,index:i,editable:false)}}header:{Text("Historial").foregroundStyle(.white)}
                }
                Section{
                    if upcoming.isEmpty{Text("No hay música en la fila").foregroundStyle(.white.opacity(0.55)).listRowBackground(Color.clear)}
                    ForEach(upcoming,id:\.offset){i,t in queueRow(t,index:i,editable:true)}
                    .onMove{from,to in player.moveQueue(from:IndexSet(from.map{$0+upcomingStart}),to:to+upcomingStart)}
                }header:{Text("Seguir reproduciendo").foregroundStyle(.white)}
                if player.autoplay{
                    let candidates=library.autoplayCandidates().filter{t in !player.queue.contains(where:{$0.id==t.id})}
                    Section{
                        if candidates.isEmpty{Text("Sin más canciones disponibles en la fuente original.").font(.caption).foregroundStyle(.white.opacity(0.54)).listRowBackground(Color.clear)}
                        ForEach(Array(candidates.prefix(12))){t in
                            Button{player.enqueue(t)}label:{HStack{Artwork(track:t,side:40);VStack(alignment:.leading){Text(t.title).lineLimit(1);Text(t.artist).font(.caption).foregroundStyle(.white.opacity(0.6))};Spacer();Image(systemName:"plus")}}.foregroundStyle(.white).buttonStyle(.plain).listRowBackground(Color.clear)
                        }
                    }header:{Label("Reproducción automática",systemImage:"infinity").foregroundStyle(.white)}
                }
            }.scrollContentBackground(.hidden).listStyle(.plain).environment(\.editMode,.constant(.active))
        }.frame(maxHeight:.infinity)
    }
    private func edgeSpacing(_ w:CGFloat)->CGFloat{min(52,max(16,w*0.08))}
    private func format(_ d:Double)->String{let s=Int(max(0,d.isFinite ? d:0));return String(format:"%d:%02d",s/60,s%60)}
    private func averageColor(_ image:UIImage)->Color{
        guard let ci=CIImage(image:image),let f=CIFilter(name:"CIAreaAverage",parameters:[kCIInputImageKey:ci,kCIInputExtentKey:CIVector(cgRect:ci.extent)]),let result=f.outputImage else{return .black}
        var pixel=[UInt8](repeating:0,count:4);CIContext(options:[.workingColorSpace:NSNull()]).render(result,toBitmap:&pixel,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),format:.RGBA8,colorSpace:nil)
        return Color(red:Double(pixel[0])/255,green:Double(pixel[1])/255,blue:Double(pixel[2])/255)
    }
}
struct LyricsView:View{
    let track:MediaTrack
    @EnvironmentObject var library:MusicLibrary
    @EnvironmentObject var player:MusicPlayer
    @State private var manualUntil:Date = .distantPast
    var body:some View{
        let cues=library.lyrics[track.id] ?? []
        let active=TimedLyrics.active(cues,player.elapsed)
        if cues.isEmpty{ContentUnavailableView("Letras no disponibles",systemImage:"quote.bubble",description:Text("Puedes importar un LRC sincronizado desde el menú de la canción.")).foregroundStyle(.white).frame(maxHeight:.infinity)}
        else{
            ScrollViewReader{proxy in
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:25){
                        if active==nil{HStack(spacing:5){ForEach(0..<3,id:\.self){i in Circle().fill(.white.opacity(i==0 ? 0.9:0.28)).frame(width:7,height:7)}}.padding(.vertical,20)}
                        ForEach(Array(cues.enumerated()),id:\.element.id){i,cue in
                            Button{manualUntil = .distantPast;player.seek(cue.start)}label:{
                                Group{
                                    if i==active,!cue.words.isEmpty{Text(cue.words.reduce(into:AttributedString()){result,w in var text=AttributedString(w.text);text.foregroundColor=w.start<=player.elapsed ? .white:.white.opacity(0.35);result.append(text)})}
                                    else{Text(cue.text).foregroundStyle(i==active ? .white : .white.opacity(0.36))}
                                }.font(.system(size:33,weight:.bold)).blur(radius:i==active ? 0:0.65).frame(maxWidth:.infinity,alignment:.leading).multilineTextAlignment(.leading)
                            }.buttonStyle(.plain).id(i)
                        }
                    }.padding(.vertical,geoSpacer)
                }.scrollIndicators(.hidden)
                .simultaneousGesture(DragGesture(minimumDistance:14).onChanged{_ in manualUntil=Date().addingTimeInterval(3)})
                .onAppear{if let active{proxy.scrollTo(active,anchor:.center)}}
                .onChange(of:active){_,i in if let i,Date()>=manualUntil{withAnimation(.spring(response:0.42,dampingFraction:0.87)){proxy.scrollTo(i,anchor:.center)}}}
            }
        }
    }
    private var geoSpacer:CGFloat{40}
}
@main struct DaikiMusicApp:App{
    @StateObject private var library:MusicLibrary
    @StateObject private var player:MusicPlayer
    @StateObject private var account:GoogleAccount
    init(){
        let l=MusicLibrary();let p=MusicPlayer(library:l)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["DAIKI_PREVIEW"] != nil {l.preview();p.preview()}
        #endif
        _library=StateObject(wrappedValue:l);_player=StateObject(wrappedValue:p);_account=StateObject(wrappedValue:GoogleAccount(library:l))
    }
    var body:some Scene{WindowGroup{RootView().environmentObject(library).environmentObject(player).environmentObject(account)}}
}
