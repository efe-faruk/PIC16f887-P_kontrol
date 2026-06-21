;*******************************************************************************
;   DOSYA:      PID_CTRL.ASM
;   AÇIKLAMA:   Oransal (P) Kontrol Algoritması ve PWM Sürüşü
;   
;   ÖZELLİKLER:
;     1. Hassas Kp: Kp değeri 256'ya bölünmüş kabul edilir (Fixed Point Math).
;     2. Dead Band (Ölü Bölge): Hata +/- 50 birimden küçükse motor durur.
;        (Amaç: Motorun hedef etrafında titremesini önlemek)
;     3. Max Saturation: PWM değeri 1023'ü (10 bit) aşarsa kısıtlanır.
;     4. Min Saturation (Stiction Compensation): Eğer motor hareket edecekse,
;        kalkış torkunu yenmek için minimum PWM (yaklaşık 400) uygulanır.
;*******************************************************************************

PID_Hesapla
    ; --- ADIM 1: HATA HESAPLA (Hata = Hedef - Mevcut) ---
    
    ; Hedef -> ACCb
    movf    Hedef_LO, W
    movwf   ACCbLO
    movf    Hedef_HI, W
    movwf   ACCbHI

    ; Mevcut -> ACCa
    movf    Mevcut_LO, W
    movwf   ACCaLO
    movf    Mevcut_HI, W
    movwf   ACCaHI

    ; Çıkarma: ACCb = ACCb - ACCa
    call    D_sub       ; Sonuç (HATA) ACCb içinde

    ; --- ADIM 2: DEAD BAND (ÖLÜ BÖLGE KONTROLÜ) ---
    ; Hata aralığı: -50 < Hata < 50 ise motoru durdur.
    ; Kodda kullanılan sınırlar: 
    ;   Pozitif Sınır: 0x19 (50)
    ;   Negatif Sınır: 0xE7 (-50 için Low Byte karşılaştırması)
    
    ; Pozitif mi Negatif mi?
    BTFSC   ACCbHI, 7       ; Bit 7 = 1 ise sayı negatiftir
    GOTO    CHECK_NEG_DB    ; Negatif kontrolüne git
    
    ; --- Pozitif Deadband Kontrolü (Hata < 50 mi?) ---
    MOVF    ACCbHI, F       ; Üst byte 0 mı? (Büyük pozitif mi?)
    BTFSS   STATUS, Z
    GOTO    PID_CALC_START  ; Değilse (büyük hata), hesaplamaya geç
    
    MOVLW   0X19            ; 25 Desimal
    SUBWF   ACCbLO, W       ; W = Hata - 50
    BTFSS   STATUS, C       ; C=0 ise (Hata < 50) demektir.
    GOTO    MOTOR_DURDUR    ; Titremeyi önlemek için dur.
    GOTO    PID_CALC_START  ; 50'den büyük, devam et.

CHECK_NEG_DB
    ; --- Negatif Deadband Kontrolü (Hata > -50 mi?) ---
    ; Hata negatif olduğunda ACCbHI genelde 0xFF olur.
    MOVLW   0xFF
    XORWF   ACCbHI, W       
    BTFSS   STATUS, Z       ; Üst byte 0xFF değilse (çok büyük negatif)
    GOTO    PID_CALC_START  ; Hesaplamaya geç
    
    MOVLW   0xE7            ; -25'nin Low Byte karşılığı (256-50 = 206)
    SUBWF   ACCbLO, W       
    BTFSC   STATUS, C       ; Eğer Hata >= 206 ise (yani -50 ile 0 arasındaysa)
    GOTO    MOTOR_DURDUR    ; Durdur
    GOTO    PID_CALC_START

PID_CALC_START
    ; --- ADIM 3: P TERİMİ HESABI (Ham Sonuç = Hata * Kp) ---
    ; Kp değerini ACCa'ya yükle
    movf    Kp_LO, W
    movwf   ACCaLO
    movf    Kp_HI, W
    movwf   ACCaHI

    ; Çarpma: ACCb * ACCa -> Sonuç ACCb:ACCc (32-bit İşaretli)
    call    D_mpyF  

    ; --- ADIM 4: YÖN VE İŞARET DÜZELTME ---
    ; Sonuç negatifse motor yönünü değiştir ve sonucu mutlak değere çevir.
    
    btfss   ACCbHI, 7       ; Sonuç Negatif mi?
    goto    MOTOR_ILERI     ; Hayır, İleri
    
MOTOR_GERI
    ; --- Geri Yön Ayarı ---
    BANKSEL PORTD
    MOVLW   0X02            ; RD1=1, RD0=0
    MOVWF   PORTD
    CLRF    PORTB
    
    ; --- Mutlak Değer Alma (2'ye Tümleyen) ---
    ; 32-bit sayıyı pozitife çeviriyoruz
    comf    ACCcLO, F
    comf    ACCcHI, F
    comf    ACCbLO, F
    comf    ACCbHI, F
    
    incf    ACCcLO, F
    btfsc   STATUS, Z
    incf    ACCcHI, F
    btfsc   STATUS, Z
    incf    ACCbLO, F
    btfsc   STATUS, Z
    incf    ACCbHI, F
    
    goto    SCALE_RESULT

MOTOR_ILERI
    ; --- İleri Yön Ayarı ---
    BANKSEL PORTD
    MOVLW   0X01            ; RD0=1, RD1=0
    MOVWF   PORTD

    CLRF    PORTB

    ; --- ADIM 5: ÖLÇEKLEME (SCALE) ---
    ; Kp katsayısı sanal olarak 256 ile çarpılmıştı.
    ; Sonucu normale döndürmek için 256'ya bölüyoruz (8 bit sağa kaydırma).
    ; Bu işlem, baytların yerini kaydırarak hızlıca yapılır.
SCALE_RESULT
    MOVF    ACCcHI, W
    MOVWF   ACCcLO          ; Yeni Low Byte
    
    MOVF    ACCbLO, W
    MOVWF   ACCcHI          ; Yeni High Byte (PWM değerinin üst kısmı burası olacak)
    
    MOVF    ACCbHI, W
    MOVWF   ACCbLO          ; Yeni Overflow Byte
    
    CLRF    ACCbHI          ; En üstü temizle

    ; --- ADIM 6: PWM LİMİTLEME ---
    ; Elimizdeki PWM Değeri: ACCcHI:ACCcLO (16-bit)
    
    ; 1. MAX LİMİT KONTROLÜ (>1023 mü?)
    ; Eğer ACCbLO > 0 ise sayı 65535'ten büyüktür -> Kesin MAX
    MOVF    ACCbLO, W
    BTFSS   STATUS, Z
    GOTO    SET_MAX_PWM

    ; 10 bit PWM max 1023'tür (0x03FF).
    ; Eğer ACCcHI >= 4 ise (4 * 256 = 1024) -> MAX PWM
    MOVLW   0x04
    SUBWF   ACCcHI, W
    BTFSC   STATUS, C       
    GOTO    SET_MAX_PWM

    ; 2. MIN LİMİT KONTROLÜ (STICTION COMPENSATION)
    ; Deadband dışındaysak motorun kesin hareket etmesi gerekir.
    ; Düşük PWM değerlerinde motor vınlar ama dönemez (sürtünme).
    ; Bu yüzden PWM < 400 ise, PWM = 400 (0x018F) olarak sabitlenir.

    ; Üst Byte (ACCcHI) Kontrolü
    MOVF    ACCcHI, W
    SUBLW   0x01            ; 1 - ACCcHI
    BTFSS   STATUS, C       ; C=0 ise ACCcHI > 1 (Örn: 200h=512) -> Yeterli Güç
    GOTO    PWM_YAZ         

    BTFSS   STATUS, Z       ; C=1 idi. Z=0 ise ACCcHI=0 demektir -> Güç çok düşük olabilir
    GOTO    FORCE_MIN_PWM   ; Alt limite zorla

    ; Alt Byte (ACCcLO) Kontrolü (Sadece ACCcHI = 1 ise buradayız)
    ; Eşik Değer: 0x8F (143). Toplamda 0x018F = 399
    MOVLW   0x8F            
    SUBWF   ACCcLO, W       
    BTFSC   STATUS, C       ; C=1 ise Değer >= 399 -> Yeterli Güç
    GOTO    PWM_YAZ         

FORCE_MIN_PWM
    ; Hesaplanan değer motoru kaldıramayacak kadar küçük.
    ; PWM = 400 (0x018F) olarak sabitleniyor.
    MOVLW   0x01
    MOVWF   ACCcHI
    MOVLW   0x8F
    MOVWF   ACCcLO
    GOTO    PWM_YAZ

MOTOR_DURDUR
    BANKSEL PORTD
    MOVLW   b'000000100'
    MOVWF   PORTD

    BANKSEL PORTB
    MOVLW   0XFF
    MOVWF   PORTB


    BANKSEL CCPR1L
    CLRF    CCPR1L          ; PWM Duty = 0
    BANKSEL CCP1CON
    BCF     CCP1CON, 4
    BCF     CCP1CON, 5
    RETURN

SET_MAX_PWM
    ; %100 Duty Cycle (1023 -> 0x03FF)
    BANKSEL CCP1CON
    BSF     CCP1CON, 4      ; LSB bitleri 1
    BSF     CCP1CON, 5
    
    BANKSEL CCPR1L
    MOVLW   0xFF            ; MSB bitleri 1
    MOVWF   CCPR1L
    RETURN

PWM_YAZ
    ; Hesaplanan ACCcHI:ACCcLO değerini PWM registerlarına (CCP1) işle
    ; CCP modülü 10-bittir.
    ; En düşük 2 bit -> CCP1CON<5:4>
    ; Üst 8 bit      -> CCPR1L
    
    BANKSEL CCP1CON
    MOVF    ACCcLO, W
    ANDLW   b'00000011'     ; Son 2 biti maskele
    MOVWF   w_temp
    
    ; Bu 2 biti 4 ve 5. bitlere taşı
    RLF     w_temp, F
    RLF     w_temp, F
    RLF     w_temp, F       
    RLF     w_temp, W       
    
    ; Eski bitleri temizle ve yenisini yaz
    BCF     CCP1CON, 4
    BCF     CCP1CON, 5
    IORWF   CCP1CON, F

    ; Kalan 8 bit için sayıyı 2 sağa kaydır (Shift Right 2)
    BCF     STATUS, C
    RRF     ACCcHI, W       ; W = HI >> 1
    MOVWF   temp            
    RRF     ACCcLO, W       ; W = (LO >> 1) | Carry
    MOVWF   ACCcLO          
    MOVF    temp, W
    MOVWF   ACCcHI          
    
    BCF     STATUS, C
    RRF     ACCcHI, W
    MOVWF   temp
    RRF     ACCcLO, W       ; Sonuç W'de (CCPR1L değeri)
    
    BANKSEL CCPR1L
    MOVWF   CCPR1L
    
    RETURN