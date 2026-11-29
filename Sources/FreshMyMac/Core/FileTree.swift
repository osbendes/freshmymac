import Darwin
import Foundation

/// `fts(3)` ile hızlı ağaç gezme: boyut ölçümü ve tek geçişte silip ölçme.
///
/// `FileManager.enumerator` + `resourceValues` ile karşılaştırıldığında dosya başına `URL`/`NSError`
/// nesnesi oluşturmaz. Geliştirme Mac'inde ölçüldü: 150 bin dosyalık ağaçta önbellek sıcakken ~1,5×,
/// ilk okumada ~4× hızlı. (`getattrlistbulk` `fts`'ten yalnızca ~%10 hızlıydı; aynı kod silmeyi de
/// güvenle yaptığı için `fts` seçildi.)
///
/// Güvenlik: `FTS_PHYSICAL` sembolik bağlantıları izlemez (bağlantının kendisi silinir, hedefine
/// girilmez), `FTS_XDEV` başka bir diske/bağlama noktasına geçmez, `FTS_NOCHDIR` çalışma dizinini
/// değiştirmez (uygulama çok iş parçacıklıdır).
enum FileTree {
    struct Report: Sendable {
        var bytes: Int64 = 0
        var removedItems = 0
        var failedItems = 0
    }

    private static let options = FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV

    /// Dosya ya da klasörün diskte kapladığı toplam alan (`st_blocks`; APFS sıkıştırması hesaba katılır,
    /// sabit bağlantılar bir kez sayılır). Klonlar (copy-on-write) alanı paylaştığı için tahmin yüksek çıkabilir.
    static func allocatedSize(_ url: URL) -> Int64 {
        var total: Int64 = 0
        walk(url) { _, info, bytes in
            if isFile(info) { total += bytes }
        }
        return total
    }

    /// Dosyayı ya da klasörü tek geçişte siler ve gerçekten boşalan alanı toplar.
    /// Silinemeyen (kullanımda, korumalı) öğeler atlanır ve boşalmış sayılmaz.
    static func remove(_ url: URL) -> Report {
        var report = Report()
        walk(url) { entry, info, bytes in
            guard let path = entry.pointee.fts_path else { return }
            switch info {
            case FTS_DP:
                // Boşaltılamayan alt klasörde rmdir zaten başarısız olur; dosyanın kendi hatası önceden sayıldı.
                if rmdir(path) != 0, errno != ENOENT, errno != ENOTEMPTY { report.failedItems += 1 }
            case FTS_DNR, FTS_ERR, FTS_NS:
                report.failedItems += 1
            case _ where isFile(info):
                if unlink(path) == 0 {
                    report.bytes += bytes
                } else if errno != ENOENT {
                    report.failedItems += 1
                }
            default:
                break
            }
        }
        report.removedItems = report.failedItems == 0 ? 1 : 0
        return report
    }

    // MARK: - İç ayrıntılar

    private static func isFile(_ info: Int32) -> Bool {
        info == FTS_F || info == FTS_SL || info == FTS_SLNONE || info == FTS_DEFAULT
    }

    /// Her girdi için kapladığı disk bloklarını (`st_blocks × 512`) iletir. Birden çok sabit bağlantısı olan
    /// inode gezinti başına bir kez sayılır; diğer bağlantıları 0 baytla gelir (yine de silinirler).
    private static func walk(_ url: URL, _ visit: (UnsafeMutablePointer<FTSENT>, Int32, Int64) -> Void) {
        let path = strdup(url.path(percentEncoded: false))
        defer { free(path) }
        var roots: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let fts = fts_open(&roots, options, nil) else { return }
        defer { fts_close(fts) }
        var seenLinks = Set<UInt64>()
        while let entry = fts_read(fts) {
            let info = Int32(entry.pointee.fts_info)
            var bytes: Int64 = 0
            if isFile(info), let stat = entry.pointee.fts_statp {
                if stat.pointee.st_nlink <= 1 || seenLinks.insert(stat.pointee.st_ino).inserted {
                    bytes = Int64(stat.pointee.st_blocks) * 512
                }
            }
            visit(entry, info, bytes)
        }
    }
}

/// Disk işi için sınırlı paralellik. Engelleyici dosya sistemi çağrıları Swift'in iş parçacığı havuzu
/// yerine ayrı bir GCD kuyruğunda çalışır; tarama sırasında animasyonlar ve diğer async işler akmaya
/// devam eder. Çok fazla paralel gezgin APFS'de VFS kilit çekişmesine yol açar.
enum DiskIO {
    private static let queue = DispatchQueue(label: "freshmymac.disk-io", qos: .utility, attributes: .concurrent)
    static let maxConcurrency = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))

    static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Öğeleri aynı anda en fazla `maxConcurrency` tane çalıştırır; sonuçlar bitiş sırasıyla gelir.
    static func forEach<Item: Sendable, Result: Sendable>(
        _ items: [Item], _ work: @escaping @Sendable (Item) -> Result,
        isolation: isolated (any Actor)? = #isolation,
        receive: (Item, Result) -> Void
    ) async {
        await withTaskGroup(of: (Int, Result).self) { group in
            var next = 0
            func add() {
                guard next < items.count else { return }
                let index = next, item = items[index]
                next += 1
                group.addTask { (index, await run { work(item) }) }
            }
            for _ in 0..<maxConcurrency { add() }
            while let (index, result) = await group.next() {
                receive(items[index], result)
                add()
            }
        }
    }
}
