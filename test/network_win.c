#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <stdio.h>

static int simulated=0;
static ULONG WINAPI sample(ULONG family,ULONG flags,PVOID reserved,
                            PIP_ADAPTER_ADDRESSES out,PULONG size) {
    static IP_ADAPTER_UNICAST_ADDRESS address;
    static IP_ADAPTER_GATEWAY_ADDRESS_LH gateway;
    if(simulated==1) return ERROR_NO_DATA;
    if(simulated==2) return ERROR_NOT_ENOUGH_MEMORY;
    ZeroMemory(out,sizeof(*out));
    out->IfType=IF_TYPE_ETHERNET_CSMACD;
    out->IfIndex=simulated;
    out->FirstUnicastAddress=&address;
    out->FirstGatewayAddress=&gateway;
    out->OperStatus=IfOperStatusUp;
    if(simulated==3)out->Description=L"Wintun Userspace Tunnel";
    if(simulated==4)out->OperStatus=IfOperStatusDown;
    if(simulated==5)out->IfType=IF_TYPE_SOFTWARE_LOOPBACK;
    return NO_ERROR;
}
#include "../native/network.c"
#define GetAdaptersAddresses sample
#define uplink_signature simulated_link
#include "../native/network.c"
#undef uplink_signature
int main(void){
    int live=uplink_signature();
    printf("Live local uplink state: %s\n",live>0?"up":live<0?"unknown":"down");
    for(simulated=1;simulated<=5;simulated++){
        if(simulated_link()!=(simulated==2?-1:0))return simulated;
    }
    simulated=6;int first=simulated_link();
    simulated=7;if(first<=0 || simulated_link()==first)return 7;
    puts("Adapter state checks passed");
    return 0;
}
