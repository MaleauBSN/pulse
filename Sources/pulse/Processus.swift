import Foundation

/// Ce que macOS dit d'un programme en cours.
struct Processus {
    let nom: String
    let parent: pid_t
    let groupe: pid_t
    /// Le groupe qui reçoit Ctrl+C dans son terminal, ou 0 sans terminal.
    let premierPlan: pid_t

    init?(_ pid: pid_t) {
        var demande = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var infos = kinfo_proc()
        var taille = MemoryLayout<kinfo_proc>.stride
        guard pid > 1, sysctl(&demande, 4, &infos, &taille, nil, 0) == 0, taille > 0 else { return nil }
        nom = withUnsafeBytes(of: infos.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        parent = infos.kp_eproc.e_ppid
        groupe = infos.kp_eproc.e_pgid
        premierPlan = max(0, infos.kp_eproc.e_tpgid)
    }
}
