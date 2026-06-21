;*******************************************************************************
;   DOSYA:      main.asm
;   DENETLEYİCİ: PIC16F887
;   OSİLATÖR:   4MHz (Dahili)
;   
;   ÖZET:       ADC ile Mevcut ve Hedef pozisyonu okur. Timer1 kesmesi (100ms)
;               içerisinde PID algoritmasını çalıştırarak PWM üretir.
;
;   PINOUT:
;       AN0 (Pin 2)  : Mevcut Pozisyon (Feedback Pot)
;       AN1 (Pin 3)  : Hedef Pozisyon (Kontrol Pot)
;       RC2 (Pin 17) : PWM Çıkışı (Motor Hız)
;       RD0 & RD1    : H-Köprüsü Yön Kontrolü
;*******************************************************************************

    list      p=16f887           
    errorlevel -302     
    #include <p16f887.inc>       
    
    ; --- KONFİGÜRASYON BİTLERİ ---
    ; Dahili Osilatör, Watchdog Kapalı, Brown-out Reset 4.0V
    __CONFIG _CONFIG1, _FOSC_INTRC_NOCLKOUT & _WDTE_OFF & _PWRTE_OFF & _MCLRE_ON & _LVP_OFF & _CP_OFF
    __CONFIG _CONFIG2, _BOR40V & _WRT_OFF

; --- DEĞİŞKEN TANIMLAMALARI (CBLOCK) ---
    CBLOCK  0x70            ; Common RAM (Kesme bağlamını saklamak için)
        w_temp          
        status_temp
    ENDC
    
    CBLOCK  0X20            ; Bank 0 RAM
        ; DBL_ADD.ASM Değişkenleri
        ACCaLO, ACCaHI      
        ACCbLO, ACCbHI      
        ; DBL_MPYF Değişkenleri
        ACCcLO, ACCcHI      
        ACCdLO, ACCdHI      
        temp                
        sign                
        ; ADC Kütüphanesi Değişkenleri
        ADC_COUNT       
        M_SUM_LO, M_SUM_HI        
        H_SUM_LO, H_SUM_HI        
        EMA_TEMP_LO, EMA_TEMP_HI
        Hedef_LO, Hedef_HI
        Mevcut_LO, Mevcut_HI
        ; PID Kontrol Değişkenleri
        Kp_LO, Kp_HI         
    ENDC

; --- RESET VEKTÖRÜ ---
    ORG     0x0000
    GOTO    START           

; --- KESME VEKTÖRÜ (INTERRUPT) ---
    ORG     0x0004          
    
    ; 1. CONTEXT SAVING (Durumu Kaydet)
    MOVWF   w_temp          
    SWAPF   STATUS, W       
    MOVWF   status_temp     

    ; 2. Kesme Kaynağını Kontrol Et (TIMER1)
    BANKSEL PIR1
    BTFSS   PIR1, TMR1IF    ; Timer1 taşması mı?
    GOTO    EXIT_ISR        ; Değilse çık

    ; --- TIMER1 YENİDEN YÜKLEME (100ms Periyot) ---
    ; Osilatör = 4 MHz -> Komut Çevrimi = 1 us
    ; Timer1 Prescaler = 1:8 -> Timer Tick = 8 us
    ; Hedef Süre = 100,000 us
    ; Sayım Değeri = 100,000 / 8 = 12,500 adım
    ; TMR1 Preload = 65536 - 12500 = 53036 (Hex: 0xCF2C)
    
    BCF     T1CON, TMR1ON   ; Timer'ı geçici durdur
    MOVLW   0xCF
    MOVWF   TMR1H
    MOVLW   0x2C
    MOVWF   TMR1L
    BSF     T1CON, TMR1ON   ; Timer'ı tekrar başlat

    ; --- PID HESAPLAMA ---
    ; Bank 0'a geç (PID değişkenleri burada)
    BCF     STATUS, RP0
    BCF     STATUS, RP1
    
    CALL    PID_Hesapla     ; PWM değerini güncelle

    ; 3. Bayrağı Temizle
    BANKSEL PIR1
    BCF     PIR1, TMR1IF

EXIT_ISR
    ; 4. CONTEXT RESTORE (Durumu Geri Yükle)
    SWAPF   status_temp, W  
    MOVWF   STATUS          
    SWAPF   w_temp, F       
    SWAPF   w_temp, W       
    RETFIE                  

; --- ANA PROGRAM ---
START
    ; 1. OSİLATÖR AYARI (4MHz)
    BANKSEL OSCCON
    MOVLW   b'01100001'     
    MOVWF   OSCCON

    ; 2. PORT AYARLARI
    BANKSEL TRISC
    BCF     TRISC, 2        ; RC2 (PWM Output)
    
    BANKSEL TRISD
    BCF     TRISD, 0        ; RD0 (Motor Yön A)
    BCF     TRISD, 1        ; RD1 (Motor Yön B)

    BANKSEL TRISB
    MOVLW   0X00
    MOVWF   TRISB
    
    BANKSEL PORTB
    CLRF    PORTB


    ; 3. PID KAZANÇ AYARI (Kp)
    ; Kp = 1.0 (Fixed Point: 0x0100 / 256 = 1)
    BANKSEL Kp_LO
    MOVLW   .0
    MOVWF   Kp_LO
    MOVLW   .1
    MOVWF   Kp_HI

    ; 4. ADC BAŞLATMA VE ÖN YÜKLEME
    CALL    ADC_INIT        
    CALL    ADC_PRELOAD     ; Filtrelerin dolmasını bekle

    ; 5. PWM AYARLARI (1kHz Frekans)
    ; Frekans = 1kHz -> Periyot = 1000us
    ; Timer2 Prescaler = 4
    ; PR2 = [1000 / (1us * 4)] - 1 = 249
    BANKSEL PR2
    MOVLW   .249            
    MOVWF   PR2
    
    BANKSEL CCP1CON
    MOVLW   b'00001100'     ; PWM Modu Aktif
    MOVWF   CCP1CON

    BANKSEL T2CON
    MOVLW   b'00000101'     ; Timer2 On, Prescaler 1:4
    MOVWF   T2CON

    ; 6. TIMER1 AYARLARI (PID Döngüsü için)
    BANKSEL T1CON
    MOVLW   b'00110000'     ; Prescaler 1:8
    MOVWF   T1CON
    
    BANKSEL TMR1H
    MOVLW   0xCF            ; İlk yükleme (100ms)
    MOVWF   TMR1H
    MOVLW   0x2C
    MOVWF   TMR1L

    ; 7. KESMELERİ AKTİF ET
    BANKSEL PIE1
    BSF     PIE1, TMR1IE    ; Timer1 Kesmesini Aç
    
    BANKSEL INTCON
    BSF     INTCON, PEIE    ; Çevresel Kesmeler
    BSF     INTCON, GIE     ; Genel Kesmeler (Global Interrupt)

    BANKSEL T1CON
    BSF     T1CON, TMR1ON   ; Timer1 Başlat

    ; --- SONSUZ DÖNGÜ ---
MAIN_LOOP
    ; Ana döngü sadece sensör okumakla meşguldür.
    ; Motor kontrolü arka planda kesme (ISR) ile yapılır.
    
    CALL    ADC_EMA_MEVCUT  ; Mevcut konumu oku ve filtrele
    CALL    ADC_EMA_HEDEF   ; Hedef konumu oku ve filtrele
    
    GOTO    MAIN_LOOP

    ; --- KÜTÜPHANELER ---
    #include "DBL_ADD.ASM" 
    #include "DBL_MPYF.ASM"
    #include "ADC_LIB.ASM"
    #include "PID_CTRL.ASM"

    END