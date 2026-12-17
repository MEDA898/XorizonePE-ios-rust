import SwiftUI
struct Project:Decodable,Identifiable {
    let project_id:String
    let title:String
    let description:String
    var id:String {project_id}
}
struct Results:Decodable {let hits:[Project]}
struct Catalog:View {
    @State var query=""
    @State var kind=0
    @State var version="26.3"
    @State var hits:[Project]=[]
    @State var status="Выбери категорию и нажми «Найти»"
    @State var loading=false
    var body:some View {
        VStack(spacing:16) {
            Card {
                Picker("Каталог",selection:$kind){Text("Текстуры").tag(0);Text("Шейдеры").tag(1);Text("Моды").tag(2)}.pickerStyle(.segmented)
                Picker("Фильтр Java",selection:$version){Text("Java 26.3").tag("26.3");Text("Java 1.12.2").tag("1.12.2")}
                HStack{
                    TextField("Поиск на Modrinth…",text:$query).textFieldStyle(.roundedBorder)
                    Button("Найти"){Task {await search()}}
                }
                Text("Версия фильтрует каталог. Совместимость с Horizon проверяй на странице проекта.").font(.footnote).foregroundStyle(.secondary)
            }.disabled(loading)
            if loading {ProgressView("Загрузка каталога Modrinth…")}
            else if !status.isEmpty {Text(status).font(.footnote)}
            ForEach(hits){item in
                Card {
                    if let link=URL(string:"https://modrinth.com/project/"+item.id) {
                        Link(item.title,destination:link)
                    }
                    Text(item.description).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of:kind){_,_ in clear()}
        .onChange(of:version){_,_ in clear()}
    }
    func clear(){hits=[];status="Нажми «Найти»"}
    @MainActor func search() async {
        loading=true
        defer {loading=false}
        hits=[]
        do {
            var url=URLComponents(string:"https://api.modrinth.com/v2/search")!
            let type=["resourcepack","shader","mod"][kind]
            let filters=[["project_type:"+type],["versions:"+version],["open_source:true"]]
            let data=try JSONEncoder().encode(filters)
            url.queryItems=[URLQueryItem(name:"query",value:query),URLQueryItem(name:"facets",value:String(decoding:data,as:UTF8.self))]
            guard let endpoint=url.url else {throw URLError(.badURL)}
            var request=URLRequest(url:endpoint)
            request.setValue("MEDA898/voxel-ios-rust/0.17.0 (github.com/MEDA898/voxel-ios-rust)",forHTTPHeaderField:"User-Agent")
            let (response,meta)=try await URLSession.shared.data(for:request)
            guard (meta as? HTTPURLResponse)?.statusCode==200 else {throw URLError(.badServerResponse)}
            hits=try JSONDecoder().decode(Results.self,from:response).hits
            status=hits.isEmpty ? "Ничего не найдено":""
        } catch {status=error.localizedDescription}
    }
}
