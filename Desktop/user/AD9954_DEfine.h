#ifndef AD9954_DEfine_H
#define AD9954_DEfine_H

//uint
extern uint8_t CFR1_DATA[4];
extern uint8_t CFR2_DATA[3];
extern uint8_t ASF_DATA[2];
extern uint8_t FTWO_DATA[4];
extern uint32_t TRUE_FREQUENCY;



//DEFINE
#define CFR1_ADRRES 0x00  //幅度程控
#define CFR2_ADRRES 0x01  //配置时钟
#define ASF_ADRRES  0x02  //幅度
#define FTW0_ADRRES 0x04  //频率
#define SYSTEM_CLOCK 400000000
#define FTW_FRE_CHANGE_OBJ 4294967296.0

#endif
