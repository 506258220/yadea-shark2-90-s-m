// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import MapKit

struct RideHistory: View {
    @ObservedObject var ride: Ride
    @State private var period = 0
    @State private var removal: SharkTrip?
    private var records:[SharkTrip] {
        let span:[Calendar.Component] = [.day,.weekOfYear,.month]
        guard span.indices.contains(period), let dates = Calendar.current.dateInterval(of:span[period],for:Date()) else {
            return ride.trips
        }
        return ride.trips.filter { dates.contains($0.start) }
    }

    var body: some View {
        List {
            Section {
                Picker("统计周期",selection:$period) {
                    Text("今日").tag(0)
                    Text("本周").tag(1)
                    Text("本月").tag(2)
                    Text("全部").tag(3)
                }.pickerStyle(.segmented)
                let entries = records
                let distance = entries.reduce(0.0) { $0+$1.meters }/1000
                let duration = entries.reduce(0) { $0+$1.seconds }
                VStack(alignment:.leading,spacing:10) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(String(format:"%.2f",distance)).font(.system(size:43,weight:.heavy,design:.rounded)).foregroundStyle(.cyan)
                        Text("km").font(.headline)
                    }
                    Text("\(entries.count) 次  ·  \(duration / 60) 分钟  ·  均速 " +
                         String(format:"%.1f km/h",duration > 0 ? distance*3600/Double(duration) : 0))
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical,6)
                if ride.recording { Button("结束骑行并保存") { ride.finish() } }
            }
            Section {
                if let spot = ride.lastParking {
                    Button {
                        let map = MKMapItem(placemark:MKPlacemark(coordinate:spot.point.coordinate))
                        map.name = "白鲨停车点"
                        map.openInMaps(launchOptions:[MKLaunchOptionsDirectionsModeKey:MKLaunchOptionsDirectionsModeWalking])
                    } label: {
                        Label("步行去找车",systemImage:"parkingsign.circle.fill")
                    }.disabled((ride.casting || ride.recording) && !(ride.recording && ride.background))
                    Text("骑行结束时手机位置 · \(spot.date.formatted()) · ±\(Int(spot.accuracy)) m")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("删除停车点",role:.destructive) { ride.changeRider { $0.parking = nil } }
                }
                Toggle("自动记录停车点",isOn:$ride.saveParking)
                NavigationLink { ChargeBook(ride:ride,battery:ride.battery) } label: {
                    Label("充电记录",systemImage:"bolt.fill")
                }
            } footer: { Text("停车点取自结束记录前 10 秒内的手机定位。找车会打开系统地图。") }
            Section("骑行历史") {
                if records.isEmpty { Text("这个周期还没有行程").foregroundStyle(.secondary) }
                ForEach(records) { entry in
                    NavigationLink { TripPage(trip:entry,url:ride.files.csv(entry)) } label: {
                        VStack(alignment:.leading,spacing:5) {
                            Text("\(entry.km) km    \(entry.seconds/60) 分 \(entry.seconds%60) 秒").font(.headline)
                            Text(entry.start.formatted() + (entry.finished ? "" : " · 中断恢复"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions {
                        Button("删除",role:.destructive) { removal = entry }
                    }
                }
            }
        }
        .navigationTitle("骑行")
        .alert("删除行程及轨迹？",isPresented:Binding(get:{removal != nil},set:{ if !$0 { removal = nil } }),presenting:removal) { item in
            Button("删除",role:.destructive) { ride.deleteTrip(item) }
            Button("取消",role:.cancel) {}
        }
    }
}

private struct TripPage: View {
    let trip: SharkTrip
    let url: URL
    @State private var points: [Geo] = []
    var body: some View {
        List {
            Section {
                if !points.isEmpty {
                    TripMap(points:points).frame(height:245).listRowInsets(EdgeInsets())
                }
                LabeledContent("开始",value:trip.start.formatted())
                LabeledContent("行程",value:trip.km+" km")
                LabeledContent("用时",value:"\(trip.seconds / 60) 分 \(trip.seconds % 60) 秒")
                LabeledContent("平均车速",value:String(format:"%.1f km/h",trip.average))
                LabeledContent("GPS 最高车速",value:String(format:"%.1f km/h",trip.peak))
                if let a = trip.initialSOC, let b = trip.finalSOC {
                    LabeledContent("起止电量",value:"\(a)% → \(b)%")
                }
                ShareLink(item:url) { Label("导出 CSV（含经纬度）",systemImage:"square.and.arrow.up") }
            } footer: { Text("地图会向系统地图服务请求对应区域。") }
        }.navigationTitle("行程详情")
        .task {
            let source = url
            points = await Task.detached {
                guard let csv = try? String(contentsOf:source,encoding:.utf8) else { return [Geo]() }
                return csv.split(separator:"\n").dropFirst().compactMap { line -> Geo? in
                    let fields = line.split(separator:",",omittingEmptySubsequences:false)
                    guard fields.count == 6 else { return nil }
                    return Geo("\(fields[2]),\(fields[1])")
                }
            }.value
        }
    }
}

private struct TripMap: UIViewRepresentable {
    let points:[Geo]
    final class Delegate: NSObject,MKMapViewDelegate {
        func mapView(_ mapView:MKMapView,rendererFor overlay:MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay:overlay) }
            let r = MKPolylineRenderer(polyline:line)
            r.strokeColor = .systemBlue
            r.lineWidth = 5
            return r
        }
    }
    func makeCoordinator() -> Delegate { Delegate() }
    func makeUIView(context:Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let p = points.map(\.coordinate)
        let line = MKPolyline(coordinates:p,count:p.count)
        map.addOverlay(line)
        if let first = p.first {
            map.setRegion(MKCoordinateRegion(center:first,latitudinalMeters:450,longitudinalMeters:450),animated:false)
            let pin = MKPointAnnotation()
            pin.coordinate = first
            pin.title = "起点"
            map.addAnnotation(pin)
        }
        if let last = p.last, p.count > 1 {
            let pin = MKPointAnnotation()
            pin.coordinate = last
            pin.title = "终点"
            map.addAnnotation(pin)
            let bounds = line.boundingMapRect.insetBy(dx:-250,dy:-250)
            map.setVisibleMapRect(bounds,edgePadding:UIEdgeInsets(top:52,left:32,bottom:35,right:32),animated:false)
        }
        return map
    }
    func updateUIView(_ map:MKMapView,context:Context) {}
}

struct ChargeBook: View {
    @ObservedObject var ride: Ride
    @ObservedObject var battery: Battery
    @State private var level = 50
    @State private var delete: SharkCharge?
    private var ongoing: SharkCharge? {
        ride.rider.charges.first(where:{ $0.end == nil })
    }
    var body: some View {
        List {
            Section {
                LabeledContent("累计等效充电",value:String(format:"%.2f 次",ride.rider.cycles))
                if let ongoing {
                    Text("开始于 \(ongoing.start.formatted()) · \(ongoing.from)%")
                }
                Stepper("当前电量 \(level)%",value:$level,in:0...100)
                Slider(value:Binding(get:{Double(level)},set:{level = Int($0)}),in:0...100,step:1)
                if let v = battery.value {
                    Button("使用车辆读数 \(v)%") { level = v }
                }
                Button(ongoing == nil ? "开始记录充电" : "结束并保存") {
                    ride.changeRider { data in
                        if let entry = ongoing, let i = data.charges.firstIndex(where:{$0.id == entry.id}) {
                            data.charges[i].end = Date()
                            data.charges[i].to = level
                        } else { data.charges.insert(SharkCharge(from:level),at:0) }
                    }
                }.disabled(level < (ongoing?.from ?? 0))
            } footer: { Text("手动记账，不控制充电。累计增加 100% 算一次等效充电，电池管理系统的统计可能不同。") }
            Section("全部记录") {
                ForEach(ride.rider.charges) { entry in
                    VStack(alignment:.leading) {
                        Text(entry.start.formatted())
                        if let end = entry.end, let to = entry.to {
                            Text("\(entry.from)% → \(to)% · \(Int(end.timeIntervalSince(entry.start)/60)) 分钟")
                        } else { Text("记录中 · \(entry.from)%") }
                    }.swipeActions {
                        Button("删除",role:.destructive) { delete = entry }
                    }
                }
            }
        }.navigationTitle("充电记录")
        .onAppear { level = battery.value ?? ongoing?.from ?? 50 }
        .alert("删除充电记录？",isPresented:Binding(get:{delete != nil},set:{if !$0 { delete = nil }}),presenting:delete) { item in
            Button("删除",role:.destructive) { ride.changeRider { $0.charges.removeAll { $0.id == item.id } } }
            Button("取消",role:.cancel) {}
        }
    }
}
