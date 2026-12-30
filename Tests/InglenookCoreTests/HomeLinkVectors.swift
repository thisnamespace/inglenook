import Foundation

/// The bytes both halves of the home link are checked against. Everything in them is invented: the keys are
/// SHA-256 of a few words, and there is no such home. They were made in Python with fixed ephemeral keys, and
/// opened there with two other HPKE libraries. If one of these tests fails, the messages have changed, and
/// every phone already linked would stop being understood.
enum HomeLinkVectors {
    static let homeSealPrivate = "0d22c792a9e97fc4ab361f5ab6d18396e52aa8c7af238b59eb06a1d52f23816e"
    static let homeSealPublic = "158a26b26f3eb5353b06e3756c6a7f15cb4101acb5c7e407d4ff4c56747b0339"
    static let homeSignPrivate = "f1b239603c46238a5df0b7bd92f63996cfbe6d16ce1e049137a122f64df6c346"
    static let homeSignPublic = "4dd5436d131f49eb779de730b42d2d8efefa3cddb99be1ed88ed8e3e64de396f"
    static let phoneSealPrivate = "d99037874810746eb6039cdc422396d1e6c045f6875cc88384891680bd5d7d1d"
    static let phoneSealPublic = "b85e552cb398a0286fd087f179515050d57908842beeaa50df0af5b00ad66139"
    static let phoneSignPrivate = "3db8b0f106035a0f0b63c0f7e8c06e917c7647d57f2719436b5ecfd62feb4244"
    static let phoneSignPublic = "7a0f2b65e41af5c634560b20360b4d4d8521980ed91ac1e306d934f9918a16db"

    static let code = #"""
    {"inglenook":"home-link","v":1,"name":"Seaview","address":"http://homeassistant.local:8123","seal":"FYomsm8-tTU7BuN1bGp_FctBAay1x-QH1P9MVnR7Azk","sign":"TdVDbRMfSet3necwtC0tjv76PN25m-HtiO2OPmTeOW8","code":"z98XdgXAfFXr2qvS1lYnQw","until":"2026-12-30T08:05:00Z"}
    """#

    static let linkHeader = """
    inglenook-home-link/1
    to-home
    link
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    1
    2026-12-30T08:01:00Z
    """
    static let linkPlain = #"""
    {"code":"z98XdgXAfFXr2qvS1lYnQw","phone_name":"Robin's iPhone","seal":"uF5VLLOYoChv0IfxeVFQUNV5CIQr7qpQ3wr1sArWYTk","sign":"eg8rZeQa9cY0VgsgNgtNTYUhmA7ZGsHjBtk0-ZGKFts"}
    """#
    static let linkEnvelope = #"""
    {"v":1,"kind":"link","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":1,"t":"2026-12-30T08:01:00Z","box":"2LtfOXXO7doJ5RrQDT3GQcIe7Z0Ftr57ahYht0g9ZTWMoz6_WbzS3DV2F6Ukg5exSFwfoyp81J2RLOBjkEc8JV1pkDF1ddJZD2d9ObS-zxUGHFZb4aWa9XJmrC7VFIEU7o2mLWP2H0daWRWwbCmgGNkzT9W6eDaR5ozkcN3kceDpN7bZoKmSWCHVfWb7bljjwN8wHL0e5ZnihSYh2o9Ir3-PBiltNx5U1uGg-yzlWQjshmMMyq_VlUYubXHdwH63cMnivIXY8dKIY2y_H8I_otO2mOHqrSKnWQ","sig":"GW9iQFKHRpP9hMFOyzXM0mj6UmAxYCoLWTM9Bz78pl9Ak_6NNy2wr4OYn9I-s_81v9UiP2LlbOeOmOSDvkHCBw"}
    """#

    static let fridgeHeader = """
    inglenook-home-link/1
    to-home
    fridge
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    7
    2026-12-30T08:10:00Z
    """
    static let fridgePlain = #"""
    {"parts":["events","meals","chores","shopping"],"events":[{"id":"9f50af996954d554e732816f27832202","title":"Swimming lesson","start":"2026-12-30T16:00:00Z","end":"2026-12-30T17:00:00Z","all_day":false,"who":["Percy"]},{"id":"7772886fffc3020019066d6837bcb602","title":"Farmers’ market","start":"2026-12-31","end":"2027-01-01","all_day":true,"who":[]}],"meals":[{"day":"2026-12-30","slot":"dinner","title":"Cottage pie"}],"chores":[{"id":"f526370e8f578f1a9076a40d8618aa88","at":"2026-12-30T08:09:00Z","title":"Feed the fish","who":"Percy","due":"2026-12-30"}],"shopping":[{"id":"mince","at":"2026-12-30T08:09:00Z","text":"Mince, 650 g","done":false},{"id":"milk","at":"2026-12-30T08:09:30Z","gone":true}]}
    """#
    static let fridgeEnvelope = #"""
    {"v":1,"kind":"fridge","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":7,"t":"2026-12-30T08:10:00Z","box":"hQMbiOzO94yrJg8aN_JgpvVT0MwVGS3J28DLKwulAiijWYQbY2gGacqdR_9CjZAK8JV5i8BePSJEtkSjp98Ug65snpqLmqwos6Cda_Tgpa1DycwUBl8n0fqSIoO2Q9-bqxbXLAZKP5vZSH7CoG_g_PiAnEUabdCN62ElDG_JCS8PZGwU0YncQI12wgP6Hkz9pDOpxA3zrn2l4ieZnOetcTJY_Poc6s96_ZEm7FJ-zUz7UjIT1-MZxBXf_OXkQf8GPg0kAcAsNS-CfwEinyMyVZwYwkqXxNvgEJj_1t4UrlinNz1xKF51f571StgP1qscBaXOQyDUn5aZRvYNk1HCYj5c2joihO3jzxLtQx-MK18xWrlLDR5Bi4Zmg6hiZthpBMPq-Uhvp0MoLm5ISi6i67FhK0hFAqNWfR46fMI5Qty5QKK84wKg5VK65OFZ54zTrOkwc-wEAZDxirMX292oix4E3XTLHAqYjuolcLCy9y48bwsDMnLEcCgEfQxlpJ81gbkOOu57_S3U78Am6DQqYPbRzOqNdUYskPRaQAKwpH-TUpK2bx3UbCe8b9q98qiSk9iFwaYRSn2ETDxN6-TLsxZ3mVbfWmZ1SsCfzhLylk2hE3aFD9sxNKrKX6ROJnsiAQhLefd4fjWVqsgX1HRnhSjFSyTC-6IgdVmxGM_eDttHhSpzcgXbL93XIrlg16sfGvEOoHkJLP_1qUJN_BJvR-NGsLOUoZ0d0dPbJP6T7XN1FCrtee2eDKPHs3duSpCyoa_a4Ev40ahLiFBG_vQ297_cRFhlLI2p33TV4OFuRtrB0ux-2BV4c2o6Pv46J-peeOmqPzDNEISjBmYSkU-bkMvB7nJz59nC1aL0RU2Ngbw536l5xMALVO78uynZ1a4CzmqZw8bqgt_RW_k51kYZG-wp-Jg3J7JBhv6Gtluq_1Xg5rsfVPK6N4_a4OiaYmKGYuPi1RDxQKxf3kMpS4mTZ4oCz2SUZg6e03adMmMBF7l-","sig":"o9qngjYKhTyOUxDdFoZ9zCVOUiQQ7NAECTEjTEriNhM6G8jymO5oeUF8d7lD7oNTT__0lCA0xiJ3E4cdDrwtCw"}
    """#

    static let changesHeader = """
    inglenook-home-link/1
    to-phone
    changes
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    8
    2026-12-30T17:30:00Z
    """
    static let changesPlain = #"""
    {"changes":[{"seq":41,"at":"2026-12-30T17:20:00Z","what":"shopping.tick","id":"mince"},{"seq":42,"at":"2026-12-30T17:21:00Z","what":"chore.tick","id":"f526370e8f578f1a9076a40d8618aa88","day":"2026-12-30"},{"seq":43,"at":"2026-12-30T17:22:00Z","what":"shopping.add","id":"add-1","text":"Oat milk"}],"last":43,"more":false,"chores":[{"id":"f526370e8f578f1a9076a40d8618aa88","often":false,"many":[0,0,1,0,0,0,0],"week":[null,null,"rocket",null,null,null,null]}]}
    """#
    static let changesEnvelope = #"""
    {"v":1,"kind":"changes","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":8,"t":"2026-12-30T17:30:00Z","box":"MRxybT-4FTBaQUgI1AjxqXKKa3jUkNZy-NkI7B74TSFsAu9uJvOpeWi-P-M93-jk77M9b9Cy0iq_PdfhB1THx2Czq-dEQH6Z27EhGh0-_AmkNefrtyTwT0-FNESNgS49npwXQ5B5SJghNaM8xuCXiEjYwFBfI511xZEr3KzcnpD6rkvJiVYwSwe4RtCPRdgnI2bqSzXm-iuZMJXfW7Gya5L-FeAWRaTeEHYD4bWh_0THqjIQzNvUqjFqSWPSMLknKu4ZadHp7YBbB5pc0JcNWVjaEwticY3bhy9Go_4-bPZDRI_546nxQDsZOhcDjByqFTIIyFcXjOEXDB8GSQfVAsp4_LV8dMhzPtrFMYzQTYgytlHeHGPeuJZ9d-KEPvBCzFspdVlRYSOrmNnRg1t60dxVwoVQ6mA7seNd00XVcZEx7Ubuv8pN8eUAavE1DAQ2rRz6V0KPI-XQ1hfxDpswGUTGqyDj4MhC9I2r5sy2gUc2DUipXbPrIUwgItEAeN70dE1xTLMMssxMVht2JGLIgCuWghXN_ldXuxp-q0i5VizqjiyWjEeBFZ8lpVYmqSXfLszF2QsorAoTx2vHIPmLBst--dz_nI2GiYwixLZahpeZJfQfDwXiXHIk0oK-xDrzPnv6CdSxN0VK4jKLHA_Yom3NRwaKHh3Bj3Cz","sig":"0qLlRdBfiNHNRGB4heWPCxlP2t8gNJwMQHa-DeLI9j-FfHBIDSr-hVvshi885ODno91Mz6iMH4RwypspTebiAA"}
    """#

    static let controlHeader = """
    inglenook-home-link/1
    to-home
    control
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    9
    2026-12-30T18:00:00Z
    """
    static let controlPlain = #"""
    {"do":[{"thing":"light.kitchen","act":"off"},{"thing":"climate.lounge","act":"temperature","to":"20.5"}]}
    """#
    static let controlEnvelope = #"""
    {"v":1,"kind":"control","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":9,"t":"2026-12-30T18:00:00Z","box":"deas6-PgDF-pIR3X2xyTpFklMT_zahuC1eezBcgvPwVWC29f4cdn6Q8INluUP44kGXRVQ07liAkcoEIFWaKjUUUwveunxqhmtg_yjdr0-slX_7bun_5VzyDhh2rtnuxrDXUql7cSHBk1CzXPltghTqolMehGCiErA1jROXGw9sgH7KKb3pvyNIyyOmFKt58MC5eOpYlfd5z_","sig":"FsdQywjNsX6L3pk8Ah6ycLnQYiFbCB2QjU9niJws0hUVbBh0WdbnmVypmbtReLI-i-pHEX9SLt735I0KAakNBQ"}
    """#

    static let secureHeader = """
    inglenook-home-link/1
    to-home
    secure
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    11
    2026-12-30T18:05:04Z
    """
    static let securePlain = #"""
    {"thing":"lock.front","act":"unlock","pass":"OMR5IzXWhEaE34VfO2ML65J7u7Qpzf-gDQsU1sWTgGY","checked":"biometric","checked_at":"2026-12-30T18:05:02Z"}
    """#
    static let secureEnvelope = #"""
    {"v":1,"kind":"secure","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":11,"t":"2026-12-30T18:05:04Z","box":"-YCAJdUiYCkqF6tIBnyecsoJUfQ6jElKYTLmwLMSrFTohQE0kHK35Y-mF18cJKtqN0dEnnNSnxbElolEVsylx-KyqqWEEhDJrjo_JCtl6brU6dN5dGHnu48oIYVBf9q8iXDjEHu4mXIxAlGr3d0NJeell8RIuLyTCfg0O796SvZwcukQh7s-IfPVa50wAEjaA1H7oNZFHNOlA35hkftlCsXMF9E6pPcVrcQkKBw8_VBkYOX1Px5CsDwIsI_1e0xb0E_gCA","sig":"pd-C9lN-z8tLyK07URRNLBXOmatWcs7LFTv7U9z66fpfykl24-v6nw7j0WHgojc-2fKsAblyQh5dGE7n-VfDDQ"}
    """#

    static let chartsHeader = """
    inglenook-home-link/1
    to-home
    charts
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    12
    2026-12-30T18:15:00Z
    """
    static let chartsPlain = #"""
    {"once":"a2f4c6e8-1b3d-4f5a-8c7e-9d0b2a4c6e8f","do":"give","child":"01JH4Z8Q","chore":"Feed the fish","sticker":"rocket"}
    """#
    static let chartsEnvelope = #"""
    {"v":1,"kind":"charts","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":12,"t":"2026-12-30T18:15:00Z","box":"BIjscAat2CyjYoYzvVzR-t775zvnWxWDR6ZlmefvSWzuu3OAn52kZ7ww7snHv2IvbTXV4VISDvWVHRHWt-HnC2aqU9FW7ys4rHg8ie2WNDJuDb7X4IBB52TJU6oRvOakCMM1moE5a067G--_tGYOjjWWjygYTliMMAFoW1aJI_tJiid-3Mr5mOz3w-YbcFIGzQEXrX6zlqOAT9NWxJX4Gy7rOSVBHoHpYg","sig":"Y-hVmLr-Xlu8HmOGloyfB9oKDE79sGWweQAS_kLLXXSqtGLT5GBsmBJU_ZZ83Q7jtOilR4tyVKlp26xvM8mGBQ"}
    """#

    static let spokenHeader = """
    inglenook-home-link/1
    to-phone
    spoken
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    13
    2026-12-30T18:21:00Z
    """
    static let spokenPlain = #"""
    {"spoken":[{"id":"5b1f0e9c7d2a4c3e8f60a1b2c3d4e5f6","at":"2026-12-30T18:20:00Z","box":"0iH-9lO9XAnfy-ZcnJ1RwEsQ9noXeyY7zmdqtApFO13gzMO7bvPGTlQdJQSe_zVadAd2lwTFB52XT5D2hVccg2rc-ghVqWHJXZAAUxeRGdagSNGP4KiJl4oTh2g65PPOmukV2ny9g623X_pEOpwRHbxRE98ndXfMvQPVmLrCKYlJ8dU2OXHM8Q4kOy9dSUMSj_FLa93xCnYrQJw"}],"more":false,"forget":[]}
    """#
    static let spokenEnvelope = #"""
    {"v":1,"kind":"spoken","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":13,"t":"2026-12-30T18:21:00Z","box":"dRDVCiaF2JTDeLp1xAe7LXJGvb2Lj8S-Uf_UN-_LVGr7uoA-F4fh25U5acwySzNh3DrSuEMyfx2oO0kf-KWPDmVW6quqn8PAN3Qnpuo_Ym7aVek4-cES7CPlfKOOp2OZnuwyUVDMUmp8oEiFYp0KZc3I81TIWOm113QhnlHKOE-TI_XqsHJ_zV3lMx-Rlqx2ZHzCAmI6UGLJH1BACbA6txMxPU8D8m_VWauLk189p7OtR11UzymFdP5Tje8j_y8xwJ6kdf0VwoKRUABGxCtx-EyHIf8igw-i-40bW0g8PtA0yCePTJdrC_XTFcxQfFET3n5-9TE_sYgAgkf717qeY-1fMNpJMlIqY1HgTcjcB5ZYbMAa-0R8bihiKWePHLckvJsk0mMpZOCU0JCiyh2pPQFFxUG9JgIt2tOI2MbhoS5cJCe_CPwEuo6btriEP_C8eM0-HDoBKPXXcwa5g16TYWB7xpaRzdTOgAkF5_AOAZsdTzE","sig":"pDFfmV1REDLcj3XVSmkXKWI_U6zwmGJvsD66UkOYjLe9sgnJUYwZgLClxTctYi5MfDV9xjETN_ALgrhaafsfCg"}
    """#

    static let visitorsHeader = """
    inglenook-home-link/1
    to-home
    visitors
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    14
    2026-12-30T18:25:00Z
    """
    static let visitorsPlain = #"""
    {"once":"0d9c8b7a-6f5e-4d3c-8b2a-1f0e9d8c7b6a","add":{"room":"spare_room","from":"2027-01-08","until":"2027-01-11","temperature":19.5}}
    """#
    static let visitorsEnvelope = #"""
    {"v":1,"kind":"visitors","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":14,"t":"2026-12-30T18:25:00Z","box":"eq1qeAcEC6oNc__VhHTOSmJdcuGt_m-HUzS7rT9_0HUdP0ngwMEcgv3xYBqLizknzmTZJcAREnx_KlWbA25ItNSP7lnfetcJ9sG0d9NX0kVNahApcUeJVSbJzX2DCHJ4zRafwmzm5D1mMPPL_PpJbPR4-V7f-ZXTksx7afqmqIAq65yj-41tYCdojvvGVxNLvFCEnS9OxyUAco4GPF7uqixLQ7p4cIjqcDJIhwpZd6xPfLX-ibXi","sig":"lyFY-ODLiVMUFrzI1Nd-1PMOFZuec8WePJPCJstzhb_g2CQBV-2wk8kH8gVRbQ4AOe96-a_WBBkYl9VmeiuvAw"}
    """#

    /// What is inside the one in `spokenPlain`, sealed by itself when it was asked.
    static let saidID = "5b1f0e9c7d2a4c3e8f60a1b2c3d4e5f6"
    static let saidAt = "2026-12-30T18:20:00Z"
    static let saidPlain = #"""
    {"room":"Kitchen","question":"How long do you boil an egg?","answer":"About eight minutes for a hard one."}
    """#

    // MARK: Company logos, to the home

    static let logosHeader = """
    inglenook-home-link/1
    to-home
    logos
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    15
    2026-12-30T18:30:00Z
    """
    static let logosPlain = #"""
    {"list":[{"id":"acorn","site":"acorn.example"},{"id":"harbour","site":"harbour.example"}]}
    """#
    static let logosEnvelope = #"""
    {"v":1,"kind":"logos","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":15,"t":"2026-12-30T18:30:00Z","box":"unJ1FOlcWXsXXgbikNOZKa3peaQCa02w3Nw3ZI_qyzVmfV88WfDCaWDDrtdZBf3ljckqmuHYfFptJBiPLuAtyh4UP3ddOfLecrX4Efyc_HjLgWeQcIgOPuQ16KjpR0um4pIUrtvekJG9MjcgN2R3OjM8BUg0TXAxiOw8hRyMax5uNjYyWdVjflH7","sig":"zCxAGP1VmCyX5Oui2Eb7wb2o9xGlJ8gcLZ0BUX9eYyIyNdqmkBAtXAKSdHtaHQxpofOJ7II9K_5E9MwNSAtZBw"}
    """#

    /// A flyer to pin at home (`HomePins`): a dark square on white, 16 by 12.
    static let pinHeader = """
    inglenook-home-link/1
    to-home
    pin
    7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55
    15
    2026-12-30T18:30:00Z
    """
    static let pinPlain = #"""
    {"once":"6c1e9f0a-2b4d-4e8f-9a7b-3c5d7e9f1a2b","do":"put","id":"pin-0f9d2c4b-7a61-4d3e-8b5c-1e2f3a4b5c6d","title":"Swimming gala","until":"2027-01-14","screens":["kitchen"],"jpeg":"_9j_4AAQSkZJRgABAQAAAQABAAD_2wBDABsSFBcUERsXFhceHBsgKEIrKCUlKFE6PTBCYFVlZF9VXVtqeJmBanGQc1tdhbWGkJ6jq62rZ4C8ybqmx5moq6T_wAALCAAMABABAREA_8QAFQABAQAAAAAAAAAAAAAAAAAAAAX_xAAdEAABAwUBAAAAAAAAAAAAAAADARETAAIFEjFh_9oACAEBAAA_AKWbyRsfDDaO6TZ90VeN77TCZI2QmmtHbHq2iKnX98qgUATtMIZG5vaitQQAgeEQxv3S1Eev_9k"}
    """#
    static let pinEnvelope = #"""
    {"v":1,"kind":"pin","phone":"7c0e4b1a-52d3-4f6e-9a18-0d3b6f2c9e55","n":15,"t":"2026-12-30T18:30:00Z","box":"NOABZfuDC6r6T0bmrjxzsrIcRuqDH7TnqTu_x_dEBFgsbelbnqghZkBqysIN3rr5UaWWgjLBE5X_29lY0ur1jvfewyuufE-vdjGdNtVFJplHBB4-g8pBNWmB0vmz3liOmn7N26962Gq36HqrjrcLfWpsCPy-1KlOZAILoOEfFJhepwlUTaB2zYIdc4Abn2Y2zs-VySXFc1BgQsI9XAMZfFksqbZ0A18VtllmejC5z0HwPELQ4evoshK--2jO6gHZvJIA7arlZL8I_SkwGryEOtfB_2qLRpYNPpp_5Y5EintPfXyHEuaBbiv4nNjWC_GfNaVmX1_JOFFnjgRVxPQboRUEPPpQK1Nza4vMnrtEYWwSxbKotUA3QNPfMFc_WwsCVX94XMhfLWs_fb_1bvG68u_e-7TTzCr4aWTIdO_BPiOj8unyZWpu3B2o2voKMiECA8WExBgRIzlIjBHtiPQoHQtg-yEMFo3MFMjL2Z-FDyUI86LC0tqlYUeCUJsfg0GakuPHFh0Z2zZrkMxq-Sh5MIPDg7AKTcTbStxDTR3lhr9y16nfML96dEZNNIUSQvd8lAt3IgY2oxINpxdl5GFSS10_a2URN57Pu9inrMQ7814iKvl309L-UV5F2xB7yrWtyQ5aWecuCo8ZzK1RGaK0Xr4sLunV6NvCPUhfxFh1r41O1i1KqvR46AUYH_57hQ","sig":"S9HKKWMSpPH7JkKwzmoFwLsMs-defwoigOuwdAlsZHmnjiX1c88iM33N_GpW-tkad2GkacPgY64y9dcRVTnaAQ"}
    """#
}
